#!/usr/bin/env bash
set -Eeuo pipefail

ACTION='preflight'
SERVER=''
NODE_NAME='VPS-Proxy'
MODE='apple-auto'
DOMAIN=''
ACME_EMAIL=''
REALITY_SNI=''
CERT_IDENTITY=''
CONFIG='/etc/sing-box/config.json'
BACKUP_ROOT='/var/backups/deploy-secure-vps-proxy'
BACKUP_DIR=''
CONFIG_MOVED=0
OLD_CONFIG_EXISTS=0

usage() {
  cat <<'USAGE'
remote_install.sh --preflight|--apply --server HOST --node-name NAME --mode MODE [--domain DOMAIN --acme-email EMAIL] [--reality-sni HOST]
USAGE
}
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS  %s\n' "$*"; }
warn() { printf 'WARN  %s\n' "$*"; }

while (($#)); do
  case "$1" in
    --preflight) ACTION='preflight'; shift ;;
    --apply) ACTION='apply'; shift ;;
    --server) SERVER="${2:?}"; shift 2 ;;
    --node-name) NODE_NAME="${2:?}"; shift 2 ;;
    --mode) MODE="${2:?}"; shift 2 ;;
    --domain) DOMAIN="${2:-}"; shift 2 ;;
    --acme-email) ACME_EMAIL="${2:-}"; shift 2 ;;
    --reality-sni) REALITY_SNI="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

[[ "$(id -u)" -eq 0 ]] || die 'run as root'
[[ -n "$SERVER" ]] || die '--server is required'
[[ "$MODE" =~ ^(apple-auto|balanced|tcp-only|minimal-universal)$ ]] || die 'unsupported mode'
[[ "$NODE_NAME" =~ ^[A-Za-z0-9._-]{1,64}$ ]] || die 'unsafe node name'
[[ -z "$DOMAIN" || "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || die 'unsafe domain'
[[ -z "$REALITY_SNI" || "$REALITY_SNI" =~ ^[A-Za-z0-9.-]+$ ]] || die 'unsafe REALITY SNI'

export DEBIAN_FRONTEND=noninteractive

check_os() {
  [[ -r /etc/os-release ]] || die 'cannot identify operating system'
  # shellcheck disable=SC1091
  . /etc/os-release
  [[ "${ID:-}" == debian || "${ID_LIKE:-}" == *debian* ]] || die "unsupported OS: ${ID:-unknown}"
  command -v systemctl >/dev/null || die 'systemd is required'
  command -v apt-get >/dev/null || die 'apt-get is required'
  command -v ss >/dev/null || die 'iproute2/ss is required for port preflight'
  command -v curl >/dev/null || die 'curl is required for reachability preflight'
  command -v getent >/dev/null || die 'getent is required for DNS preflight'
  command -v openssl >/dev/null || die 'openssl is required for TLS preflight'
  command -v python3 >/dev/null || die 'python3 is required'
  pass "supported OS: ${PRETTY_NAME:-$ID}"
}

port_used() {
  local proto="$1" port="$2"
  if [[ "$proto" == tcp ]]; then
    ss -H -ltn 2>/dev/null | awk -v p=":$port" '$4 ~ p"$" {found=1} END {exit !found}'
  else
    ss -H -lun 2>/dev/null | awk -v p=":$port" '$4 ~ p"$" {found=1} END {exit !found}'
  fi
}

preflight() {
  check_os
  if [[ "$(df -Pk / | awk 'NR==2 {print $4}')" -ge 1048576 ]]; then
    pass 'at least 1 GiB free on /'
  else
    die 'less than 1 GiB free on /'
  fi
  if timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -qx yes; then pass 'system clock synchronized'; else warn 'system clock synchronization not confirmed'; fi
  if [[ -e /etc/sing-box/config.json || -e /etc/systemd/system/sing-box.service || -e /etc/x-ui/x-ui.db ]]; then
    die 'existing sing-box/Xray/3x-ui ownership detected; do not overwrite it with the one-click path'
  fi
  if [[ -e /etc/letsencrypt/renewal-hooks/deploy/sing-box-reload.sh ]]; then
    die 'an existing sing-box certificate deploy hook was found; review ownership before changing it'
  fi
  if [[ -e /etc/apt/sources.list.d/sagernet.sources || -e /etc/apt/keyrings/sagernet.asc ]]; then
    die 'an existing sing-box APT source was found; review ownership before changing it'
  fi
  if port_used tcp 443; then die 'TCP 443 is occupied'; else pass 'TCP 443 is available'; fi
  if [[ "$MODE" == apple-auto || "$MODE" == balanced ]]; then
    if port_used udp 443; then die 'UDP 443 is occupied'; else pass 'UDP 443 is available'; fi
  fi
  if [[ "$MODE" != minimal-universal ]]; then
    if port_used tcp 8443; then die 'TCP 8443 is occupied'; else pass 'TCP 8443 is available'; fi
  fi
  if [[ -n "$DOMAIN" ]]; then
    if getent ahosts "$DOMAIN" | awk '{print $1}' | grep -Fxq "$SERVER"; then
      pass "DNS $DOMAIN resolves to $SERVER"
    else
      die "DNS $DOMAIN does not currently resolve to $SERVER; fix DNS before apply"
    fi
    CERT_IDENTITY="$DOMAIN"
  else
    python3 - "$SERVER" <<'PY' || die 'without --domain, --server must be a public IPv4 or IPv6 address'
import ipaddress, sys
ip = ipaddress.ip_address(sys.argv[1])
raise SystemExit(0 if ip.is_global else 1)
PY
    CERT_IDENTITY="$SERVER"
    pass "public IP certificate identity: $CERT_IDENTITY"
  fi
  if [[ "$MODE" != minimal-universal && -n "$REALITY_SNI" ]]; then
    if curl -fsSL --max-time 10 -o /dev/null "https://$REALITY_SNI/"; then
      pass "REALITY target $REALITY_SNI is reachable from VPS"
    else
      die "REALITY target $REALITY_SNI failed HTTPS reachability"
    fi
    printf '' | openssl s_client -connect "$REALITY_SNI:443" -servername "$REALITY_SNI" -tls1_3 2>/dev/null | grep -Eq 'Protocol *: TLSv1.3|New, TLSv1.3' || die "REALITY target $REALITY_SNI does not pass TLS 1.3 handshake"
    if getent ahosts "$REALITY_SNI" | awk '{print $1}' | grep -Fxq "$SERVER"; then die 'REALITY target resolves to the VPS; choose a separate site'; fi
  elif [[ "$MODE" != minimal-universal ]]; then
    warn 'REALITY SNI not supplied; the agent must choose and test one from both networks before apply'
  fi
  if port_used tcp 80; then die 'TCP 80 is occupied; standalone ACME validation cannot run'; else pass 'TCP 80 is available for ACME'; fi
  if systemctl is-active --quiet ufw 2>/dev/null; then pass 'UFW is active; rules will be additive'; else warn 'host firewall is not confirmed active; provider firewall must be checked separately'; fi
  pass "preflight mode=$MODE, domain=$DOMAIN"
}

install_packages() {
  apt-get update -y
  apt-get install -y --no-install-recommends ca-certificates curl openssl python3 python3-venv python3-pip iproute2 cron
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://sing-box.app/gpg.key -o /etc/apt/keyrings/sagernet.asc
  chmod 0644 /etc/apt/keyrings/sagernet.asc
  cat >/etc/apt/sources.list.d/sagernet.sources <<'EOF'
Types: deb
URIs: https://deb.sagernet.org/
Suites: *
Components: *
Enabled: yes
Signed-By: /etc/apt/keyrings/sagernet.asc
EOF
  apt-get update -y
  apt-get install -y --no-install-recommends sing-box
  command -v sing-box >/dev/null || die 'sing-box installation failed'
  local sb_version
  sb_version=$(sing-box version | awk 'NR==1 {print $3}')
  python3 - "$sb_version" <<'PY' || die 'sing-box 1.12 or newer is required for AnyTLS'
import re, sys
m = re.search(r'(\d+)\.(\d+)', sys.argv[1])
raise SystemExit(0 if m and tuple(map(int, m.groups())) >= (1, 12) else 1)
PY
  getent group sing-box >/dev/null 2>&1 || groupadd --system sing-box
  id sing-box >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /var/lib/sing-box --shell /usr/sbin/nologin --gid sing-box sing-box
}

install_certbot() {
  python3 - <<'PY' || die 'IP certificate mode requires Python 3.10+ (Debian 12 / Ubuntu 22.04 or newer)'
import sys
raise SystemExit(0 if sys.version_info >= (3, 10) else 1)
PY
  python3 -m venv /opt/certbot
  /opt/certbot/bin/pip install --disable-pip-version-check --upgrade pip setuptools wheel
  /opt/certbot/bin/pip install --disable-pip-version-check --upgrade 'certbot>=5.4,<6'
  ln -sfn /opt/certbot/bin/certbot /usr/local/bin/certbot
  local version
  version=$(certbot --version 2>&1 | awk '{print $2}')
  python3 - "$version" <<'PY' || die 'Certbot 5.4 or newer is required for trusted IP certificates'
import sys
parts = tuple(int(x) for x in sys.argv[1].split('.')[:2])
raise SystemExit(0 if parts >= (5, 4) else 1)
PY
  pass "installed Certbot $version in isolated environment"
}

make_backup() {
  local stamp backup
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  backup="$BACKUP_ROOT/$stamp"
  install -d -m 0700 "$backup"
  [[ ! -e /etc/sing-box ]] || cp -a /etc/sing-box "$backup/"
  [[ ! -f /etc/sing-box/config.json ]] || OLD_CONFIG_EXISTS=1
  [[ ! -e /etc/systemd/system/sing-box.service ]] || cp -a /etc/systemd/system/sing-box.service "$backup/"
  [[ ! -e /etc/sysctl.d/99-deploy-secure-vps-proxy.conf ]] || cp -a /etc/sysctl.d/99-deploy-secure-vps-proxy.conf "$backup/"
  ss -lntup >"$backup/listeners.txt" 2>&1 || true
  (ufw status verbose >"$backup/ufw.txt" 2>&1 || true)
  printf 'backup=%s\n' "$backup" >"$backup/rollback.txt"
  BACKUP_DIR="$backup"
}

rollback_on_error() {
  local rc=$?
  trap - ERR
  if [[ "$CONFIG_MOVED" -eq 1 && -n "$BACKUP_DIR" ]]; then
    systemctl stop sing-box >/dev/null 2>&1 || true
    if [[ "$OLD_CONFIG_EXISTS" -eq 1 && -f "$BACKUP_DIR/sing-box/config.json" ]]; then
      install -m 0640 "$BACKUP_DIR/sing-box/config.json" "$CONFIG"
      systemctl daemon-reload >/dev/null 2>&1 || true
      systemctl start sing-box >/dev/null 2>&1 || true
      printf 'ROLLBACK: restored previous sing-box configuration from %s\n' "$BACKUP_DIR" >&2
    else
      rm -f "$CONFIG"
      systemctl disable --now sing-box >/dev/null 2>&1 || true
      printf 'ROLLBACK: removed newly-created sing-box configuration; backup=%s\n' "$BACKUP_DIR" >&2
    fi
  fi
  exit "$rc"
}
trap rollback_on_error ERR

issue_certificate() {
  CERT_IDENTITY="${DOMAIN:-$SERVER}"
  local live_dir='/etc/letsencrypt/live/'"$CERT_IDENTITY"
  local -a account_args
  if [[ -n "$ACME_EMAIL" ]]; then
    account_args=(--email "$ACME_EMAIL")
  else
    account_args=(--register-unsafely-without-email)
  fi
  if systemctl is-active --quiet ufw 2>/dev/null; then ufw allow 80/tcp >/dev/null; fi
  if [[ ! -s "$live_dir/fullchain.pem" || ! -s "$live_dir/privkey.pem" ]]; then
    if port_used tcp 80; then die 'TCP 80 is occupied; free it or use a separately reviewed DNS-01 plan'; fi
    if [[ -n "$DOMAIN" ]]; then
      certbot certonly --standalone --preferred-challenges http --non-interactive --agree-tos "${account_args[@]}" -d "$DOMAIN"
    else
      certbot certonly --standalone --preferred-challenges http --non-interactive --agree-tos "${account_args[@]}" \
        --preferred-profile shortlived --ip-address "$SERVER"
    fi
  elif ! openssl x509 -in "$live_dir/fullchain.pem" -noout -checkend 172800 >/dev/null 2>&1; then
    certbot renew --non-interactive
  fi
  openssl x509 -in "$live_dir/fullchain.pem" -noout -checkend 172800 >/dev/null 2>&1 || die 'certificate is missing or expires too soon'
  install -d -m 0750 /etc/sing-box/certs
  install -m 0644 "$live_dir/fullchain.pem" /etc/sing-box/certs/fullchain.pem
  install -m 0640 "$live_dir/privkey.pem" /etc/sing-box/certs/privkey.pem
  chown -R root:sing-box /etc/sing-box/certs 2>/dev/null || true
  install -d -m 0755 /etc/letsencrypt/renewal-hooks/deploy
  cat >/etc/letsencrypt/renewal-hooks/deploy/sing-box-reload.sh <<'HOOK'
#!/usr/bin/env bash
set -Eeuo pipefail
DOMAIN_DIR="/etc/letsencrypt/live/${RENEWED_LINEAGE##*/}"
install -m 0644 "$DOMAIN_DIR/fullchain.pem" /etc/sing-box/certs/fullchain.pem
install -m 0640 "$DOMAIN_DIR/privkey.pem" /etc/sing-box/certs/privkey.pem
chown root:sing-box /etc/sing-box/certs/* 2>/dev/null || true
systemctl reload-or-restart sing-box
HOOK
  chmod 0750 /etc/letsencrypt/renewal-hooks/deploy/sing-box-reload.sh
  certbot renew --dry-run
  cat >/etc/systemd/system/vps-proxy-cert-renew.service <<'EOF'
[Unit]
Description=Renew short-lived VPS proxy certificate

[Service]
Type=oneshot
ExecStart=/usr/local/bin/certbot renew --quiet
EOF
  cat >/etc/systemd/system/vps-proxy-cert-renew.timer <<'EOF'
[Unit]
Description=Renew VPS proxy certificate twice daily

[Timer]
OnCalendar=*-*-* 00,12:17:00
RandomizedDelaySec=30m
Persistent=true

[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload
  systemctl enable --now vps-proxy-cert-renew.timer >/dev/null
}

generate_values() {
  local keypair
  if [[ "$MODE" != minimal-universal ]]; then
    if ! curl -fsSL --max-time 10 -o /dev/null "https://$REALITY_SNI/"; then
      die "REALITY target $REALITY_SNI failed HTTPS reachability"
    fi
    if getent ahosts "$REALITY_SNI" | awk '{print $1}' | grep -Fxq "$SERVER"; then die 'REALITY target resolves to the VPS'; fi
    keypair=$(sing-box generate reality-keypair)
    REALITY_PRIVATE=$(awk '/PrivateKey/ {print $2}' <<<"$keypair")
    REALITY_PUBLIC=$(awk '/PublicKey/ {print $2}' <<<"$keypair")
    [[ -n "$REALITY_PRIVATE" && -n "$REALITY_PUBLIC" ]] || die 'failed to generate REALITY keypair'
  else
    REALITY_SNI=''
    REALITY_PRIVATE=''
    REALITY_PUBLIC=''
  fi
  UUID=$(sing-box generate uuid)
  SHORT_ID=$(openssl rand -hex 8)
  HY2_PASSWORD=$(openssl rand -hex 24)
  TROJAN_PASSWORD=$(openssl rand -hex 24)
  ANYTLS_PASSWORD=$(openssl rand -hex 24)
  [[ ${#HY2_PASSWORD} -ge 24 && ${#TROJAN_PASSWORD} -ge 24 && ${#ANYTLS_PASSWORD} -ge 24 ]] || die 'failed to generate sufficiently random passwords'
}

write_config() {
  export CERT_IDENTITY REALITY_SNI REALITY_PRIVATE REALITY_PUBLIC SHORT_ID UUID HY2_PASSWORD TROJAN_PASSWORD ANYTLS_PASSWORD MODE
  python3 - <<'PY'
import json, os

certificate_identity = os.environ['CERT_IDENTITY']
reality_sni = os.environ['REALITY_SNI']
cfg = {
  'log': {'level': 'warn', 'timestamp': True},
  'inbounds': [],
  'outbounds': [{'type': 'direct', 'tag': 'direct'}, {'type': 'block', 'tag': 'block'}],
}
mode = os.environ['MODE']
if mode in ('apple-auto', 'balanced', 'tcp-only'):
  cfg['inbounds'].append({
    'type': 'vless', 'tag': 'vless-reality', 'listen': '0.0.0.0', 'listen_port': 443,
    'users': [{'name': 'primary', 'uuid': os.environ['UUID'], 'flow': 'xtls-rprx-vision'}],
    'tls': {'enabled': True, 'reality': {'enabled': True,
      'handshake': {'server': reality_sni, 'server_port': 443},
      'private_key': os.environ['REALITY_PRIVATE'], 'short_id': [os.environ['SHORT_ID']],
      'max_time_difference': '1m'}},
  })
if mode in ('apple-auto', 'balanced'):
  cfg['inbounds'].append({
    'type': 'hysteria2', 'tag': 'hysteria2-tls', 'listen': '0.0.0.0', 'listen_port': 443,
    'users': [{'name': 'primary', 'password': os.environ['HY2_PASSWORD']}],
    'tls': {'enabled': True, 'server_name': certificate_identity,
      'certificate_path': '/etc/sing-box/certs/fullchain.pem',
      'key_path': '/etc/sing-box/certs/privkey.pem'},
    'masquerade': {'type': 'string', 'status_code': 404, 'content': 'not found'},
  })
if mode == 'apple-auto':
  cfg['inbounds'].append({
    'type': 'anytls', 'tag': 'anytls-tls', 'listen': '0.0.0.0', 'listen_port': 8443,
    'users': [{'name': 'fallback', 'password': os.environ['ANYTLS_PASSWORD']}],
    'tls': {'enabled': True, 'server_name': certificate_identity,
      'certificate_path': '/etc/sing-box/certs/fullchain.pem',
      'key_path': '/etc/sing-box/certs/privkey.pem'},
  })
trojan_port = 443 if mode == 'minimal-universal' else 8443
if mode in ('balanced', 'tcp-only', 'minimal-universal'):
  cfg['inbounds'].append({
    'type': 'trojan', 'tag': 'trojan-tls', 'listen': '0.0.0.0', 'listen_port': trojan_port,
    'users': [{'name': 'fallback', 'password': os.environ['TROJAN_PASSWORD']}],
    'tls': {'enabled': True, 'server_name': certificate_identity,
      'certificate_path': '/etc/sing-box/certs/fullchain.pem',
      'key_path': '/etc/sing-box/certs/privkey.pem'},
  })
with open('/etc/sing-box/config.json.new', 'w', encoding='utf-8') as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write('\n')
PY
  chown root:sing-box /etc/sing-box/config.json.new 2>/dev/null || true
  chmod 0640 /etc/sing-box/config.json.new
  sing-box check -c /etc/sing-box/config.json.new
  mv -f /etc/sing-box/config.json.new "$CONFIG"
  CONFIG_MOVED=1
}

firewall_additive() {
  if systemctl is-active --quiet ufw 2>/dev/null; then
    ufw allow 443/tcp >/dev/null
    if [[ "$MODE" == apple-auto || "$MODE" == balanced ]]; then
      ufw allow 443/udp >/dev/null
    fi
    if [[ "$MODE" != minimal-universal ]]; then
      ufw allow 8443/tcp >/dev/null
    fi
    ufw allow 80/tcp >/dev/null
  else
    warn 'UFW not active; no host firewall policy was rewritten'
  fi
}

write_sysctl() {
  if sysctl net.ipv4.tcp_available_congestion_control 2>/dev/null | grep -qw bbr; then
    cat >/etc/sysctl.d/99-deploy-secure-vps-proxy.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
    sysctl --system >/dev/null
  else
    warn 'BBR is not available in the current kernel; no forced buffer tuning was applied'
  fi
}

write_result() {
  local expires
  expires=$(openssl x509 -in /etc/sing-box/certs/fullchain.pem -noout -enddate 2>/dev/null | cut -d= -f2- || true)
  export CERT_IDENTITY REALITY_SNI REALITY_PUBLIC SHORT_ID UUID HY2_PASSWORD TROJAN_PASSWORD ANYTLS_PASSWORD MODE NODE_NAME SERVER BACKUP_DIR expires
  python3 - <<'PY'
import json, os
ports = {'reality_port': 443, 'hysteria2_port': 443, 'trojan_port': 443 if os.environ['MODE'] == 'minimal-universal' else 8443}
result = {
  'schema': 1, 'node_name': os.environ['NODE_NAME'], 'server': os.environ['SERVER'],
  'mode': os.environ['MODE'], 'tls_name': os.environ['CERT_IDENTITY'], 'reality_sni': os.environ['REALITY_SNI'],
  'uuid': os.environ['UUID'], 'reality_public_key': os.environ['REALITY_PUBLIC'],
  'reality_short_id': os.environ['SHORT_ID'], 'hysteria2_password': os.environ['HY2_PASSWORD'],
  'anytls_password': os.environ['ANYTLS_PASSWORD'], 'anytls_port': 8443,
  'trojan_password': os.environ['TROJAN_PASSWORD'], 'backup_dir': os.environ['BACKUP_DIR'],
  'certificate_expires': os.environ.get('expires', ''), **ports,
}
with open('/etc/sing-box/client-result.json', 'w', encoding='utf-8') as f:
    json.dump(result, f, ensure_ascii=False, indent=2)
    f.write('\n')
PY
  chmod 0600 /etc/sing-box/client-result.json
}

apply() {
  [[ "$MODE" == minimal-universal || -n "$REALITY_SNI" ]] || die 'REALITY SNI is required for apply; test it from both the local network and this VPS first'
  preflight
  make_backup
  install_packages
  install_certbot
  issue_certificate
  generate_values
  install -d -m 0750 /etc/sing-box
  write_config
  write_sysctl
  firewall_additive
  systemctl daemon-reload
  systemctl enable sing-box >/dev/null
  systemctl restart sing-box
  sleep 2
  systemctl is-active --quiet sing-box || die 'sing-box failed to start; inspect journal and rollback.txt'
  sing-box check -c "$CONFIG"
  ss -H -ltnup | grep -Eq '(:|\])443[[:space:]]' || die 'planned 443 listener not found'
  write_result
  pass "sing-box $(sing-box version | head -1) is active"
  pass "backup stored at $BACKUP_DIR"
  pass 'private result stored at /etc/sing-box/client-result.json'
}

check_os
if [[ "$ACTION" == preflight ]]; then preflight; else apply; fi
