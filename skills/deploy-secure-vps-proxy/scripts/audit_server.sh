#!/usr/bin/env bash
set -uo pipefail

CONFIG="${1:-/etc/sing-box/config.json}"
CERT="${2:-/etc/sing-box/certs/fullchain.pem}"
MODE="${3:-balanced}"
RESULT="${4:-/etc/sing-box/client-result.json}"
fail=0
warn=0

pass() { printf 'PASS  %s\n' "$*"; }
warning() { printf 'WARN  %s\n' "$*"; warn=$((warn + 1)); }
failure() { printf 'FAIL  %s\n' "$*"; fail=$((fail + 1)); }
listener_tcp() { ss -H -lnt 2>/dev/null | awk -v p=":$1" '$4 ~ p"$" {found=1} END {exit !found}'; }
listener_udp() { ss -H -lnu 2>/dev/null | awk -v p=":$1" '$4 ~ p"$" {found=1} END {exit !found}'; }

[[ "$MODE" =~ ^(apple-auto|balanced|tcp-only|minimal-universal)$ ]] || failure "unknown mode: $MODE"

if command -v sing-box >/dev/null 2>&1; then
  version=$(sing-box version 2>/dev/null | head -1 || true)
  pass "sing-box installed: ${version:-unknown version}"
  if sing-box check -c "$CONFIG" >/dev/null 2>&1; then
    pass "active configuration validates"
  else
    failure "active configuration is invalid"
  fi
else
  failure "sing-box is not installed"
fi

if grep -Eq '"insecure"[[:space:]]*:[[:space:]]*true' "$CONFIG" 2>/dev/null; then failure "configuration enables insecure TLS"; else pass "configuration does not enable insecure TLS"; fi
if grep -Eq '"level"[[:space:]]*:[[:space:]]*"debug"' "$CONFIG" 2>/dev/null; then warning "debug logging is enabled"; else pass "debug logging is not enabled"; fi
if [[ "$MODE" == apple-auto ]]; then
  for protocol in vless hysteria2 anytls; do
    if grep -Eq '"type"[[:space:]]*:[[:space:]]*"'"$protocol"'"' "$CONFIG" 2>/dev/null; then
      pass "$protocol inbound present"
    else
      failure "$protocol inbound missing"
    fi
  done
fi
if [[ -f "$RESULT" ]]; then
  if grep -Eq 'reality_private|private_key' "$RESULT" 2>/dev/null; then failure "private key material appears in the client result"; else pass "client result does not expose the REALITY private key"; fi
else
  warning "client result file not found; secret exposure check skipped"
fi

if systemctl is-enabled sing-box >/dev/null 2>&1; then pass "service enabled"; else warning "service not enabled"; fi
if systemctl is-active sing-box >/dev/null 2>&1; then pass "service active"; else failure "service not active"; fi

if listener_tcp 443; then
  pass "TCP 443 is listening"
else
  failure "TCP 443 is not listening"
fi
if [[ "$MODE" != minimal-universal ]]; then
  if [[ "$MODE" == apple-auto || "$MODE" == balanced ]]; then
    if listener_udp 443; then pass "UDP 443 is listening"; else failure "UDP 443 is not listening"; fi
  fi
  if listener_tcp 8443; then pass "TCP 8443 is listening"; else failure "TCP 8443 is not listening"; fi
fi

if [[ -r "$CERT" ]]; then
  if openssl x509 -in "$CERT" -noout -checkend 172800 >/dev/null 2>&1; then
    pass "certificate valid beyond 48 hours"
  else
    failure "certificate expires within 48 hours or is invalid"
  fi
  san=$(openssl x509 -in "$CERT" -noout -ext subjectAltName 2>/dev/null | tail -n +2 | tr '\n' ' ' || true)
  if [[ -n "$san" ]]; then pass "certificate SAN present: $san"; else warning "certificate SAN could not be read"; fi
else
  failure "certificate copy is not readable"
fi

if systemctl is-enabled vps-proxy-cert-renew.timer >/dev/null 2>&1 || systemctl is-enabled certbot.timer >/dev/null 2>&1 || [[ -x /etc/letsencrypt/renewal-hooks/deploy/sing-box-reload.sh ]]; then
  pass "certificate renewal path is present"
else
  warning "certificate renewal timer or deploy hook not found"
fi

if timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -qx yes; then pass "system clock synchronized"; else warning "system clock is not confirmed synchronized"; fi
if sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null | grep -qx bbr; then pass "BBR active"; else warning "BBR not active (not always available)"; fi

if systemctl is-active --quiet ufw 2>/dev/null || ufw status 2>/dev/null | grep -q '^Status: active'; then
  pass "UFW active; inspect exact rules separately"
elif systemctl is-active --quiet firewalld 2>/dev/null; then
  pass "firewalld active; inspect exact rules separately"
else
  warning "host firewall state is unknown or inactive; provider firewall still requires verification"
fi

if systemctl cat sing-box 2>/dev/null | grep -Eq '^\s*User='; then pass "service declares a non-default user setting"; else warning "service user should be reviewed"; fi

recent=$(journalctl -u sing-box --since '-10 min' --no-pager -p warning 2>/dev/null | tail -20 || true)
if [[ -z "$recent" || "$recent" == *"-- No entries --"* ]]; then pass "no recent warning-level service logs"; else warning "recent warning-level logs exist; review with secrets redacted"; fi

printf 'SUMMARY failures=%d warnings=%d\n' "$fail" "$warn"
(( fail == 0 ))
