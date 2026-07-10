#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'USAGE'
Usage:
  deploy.sh --host HOST [options]                 # read-only preflight
  deploy.sh --host HOST --apply [options]         # apply after explicit review

Options:
  --host HOST                 VPS IP or DNS name (required)
  --user USER                 SSH user (default: root; must be root)
  --port PORT                 SSH port (default: 22)
  --identity FILE             SSH private key (preferred)
  --password-stdin            read SSH password from stdin via SSHPASS
  --host-key-fingerprint FP   verify provider-console fingerprint before connecting
  --accept-new-host-key       allow first-use TOFU; weaker than a provider fingerprint
  --node-name NAME            node label (default: VPS-Proxy)
  --mode MODE                 apple-auto|balanced|tcp-only|minimal-universal (default: apple-auto)
  --domain DOMAIN             optional certificate domain; public IP certificate is default
  --acme-email EMAIL          optional ACME account email
  --reality-sni HOST          optional; auto-selected and tested when omitted
  --apply                     mutate the VPS; without it only preflight runs
  --output-dir DIR            local result directory (default: ./proxy-results-TIMESTAMP)
  -h, --help                  show this help
USAGE
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 2; }
log() { printf '%s\n' "$*" >&2; }

HOST=''
USER='root'
SSH_PORT='22'
IDENTITY=''
PASSWORD_STDIN=0
HOST_KEY_FINGERPRINT=''
ACCEPT_NEW=0
NODE_NAME='VPS-Proxy'
MODE='apple-auto'
DOMAIN=''
ACME_EMAIL=''
REALITY_SNI=''
APPLY=0
OUTPUT_DIR="./proxy-results-$(date +%Y%m%d-%H%M%S)"

while (($#)); do
  case "$1" in
    --host) HOST="${2:?missing value for --host}"; shift 2 ;;
    --user) USER="${2:?missing value for --user}"; shift 2 ;;
    --port) SSH_PORT="${2:?missing value for --port}"; shift 2 ;;
    --identity) IDENTITY="${2:?missing value for --identity}"; shift 2 ;;
    --password-stdin) PASSWORD_STDIN=1; shift ;;
    --host-key-fingerprint) HOST_KEY_FINGERPRINT="${2:?missing value for --host-key-fingerprint}"; shift 2 ;;
    --accept-new-host-key) ACCEPT_NEW=1; shift ;;
    --node-name) NODE_NAME="${2:?missing value for --node-name}"; shift 2 ;;
    --mode) MODE="${2:?missing value for --mode}"; shift 2 ;;
    --domain) DOMAIN="${2:?missing value for --domain}"; shift 2 ;;
    --acme-email) ACME_EMAIL="${2:?missing value for --acme-email}"; shift 2 ;;
    --reality-sni) REALITY_SNI="${2:?missing value for --reality-sni}"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    --output-dir) OUTPUT_DIR="${2:?missing value for --output-dir}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

[[ -n "$HOST" ]] || die '--host is required'
[[ "$USER" == 'root' ]] || die 'the reviewed installer requires SSH user root; use a root-capable maintenance window'
if [[ ! "$SSH_PORT" =~ ^[0-9]+$ ]] || ((SSH_PORT < 1 || SSH_PORT > 65535)); then
  die 'invalid SSH port'
fi
[[ "$MODE" =~ ^(apple-auto|balanced|tcp-only|minimal-universal)$ ]] || die 'invalid --mode'
[[ "$NODE_NAME" =~ ^[A-Za-z0-9._-]{1,64}$ ]] || die '--node-name must contain only ASCII letters, digits, dot, underscore, or hyphen'
[[ "$HOST" =~ ^[A-Za-z0-9._:-]+$ ]] || die 'invalid --host'
[[ -z "$DOMAIN" || "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || die 'invalid --domain'
[[ -z "$REALITY_SNI" || "$REALITY_SNI" =~ ^[A-Za-z0-9.-]+$ ]] || die 'invalid --reality-sni'
if [[ -n "$IDENTITY" ]]; then
  [[ -r "$IDENTITY" ]] || die "SSH identity is not readable: $IDENTITY"
fi
if [[ -n "$HOST_KEY_FINGERPRINT" && "$HOST_KEY_FINGERPRINT" != SHA256:* && ! "$HOST_KEY_FINGERPRINT" =~ ^[0-9A-Fa-f:]+$ ]]; then
  die '--host-key-fingerprint must be an ssh-keygen SHA256:... or hex fingerprint'
fi
[[ -z "$HOST_KEY_FINGERPRINT" || "$ACCEPT_NEW" -eq 0 ]] || die 'choose --host-key-fingerprint or --accept-new-host-key, not both'
if [[ -n "$ACME_EMAIL" && ! "$ACME_EMAIL" =~ ^[^@[:space:]]+@[^@[:space:]]+$ ]]; then
  die 'invalid --acme-email'
fi

command -v ssh >/dev/null || die 'ssh is required'
command -v scp >/dev/null || die 'scp is required'
command -v python3 >/dev/null || die 'python3 is required to render client profiles'

select_reality_sni() {
  local candidate
  command -v curl >/dev/null || die 'curl is required to auto-select a REALITY target'
  command -v openssl >/dev/null || die 'openssl is required to auto-select a REALITY target'
  for candidate in www.samsung.com www.yahoo.co.jp www.asus.com www.mozilla.org www.bbc.co.uk www.nvidia.com; do
    if curl -fsSL --connect-timeout 5 --max-time 10 -o /dev/null "https://$candidate/" \
      && printf '' | openssl s_client -connect "$candidate:443" -servername "$candidate" -tls1_3 2>/dev/null | grep -Eq 'Protocol *: TLSv1.3|New, TLSv1.3'; then
      REALITY_SNI="$candidate"
      log "Auto-selected live REALITY target: $REALITY_SNI"
      return 0
    fi
  done
  die 'no candidate REALITY target passed local TLS 1.3 tests; provide --reality-sni explicitly'
}

if [[ -z "$REALITY_SNI" && "$MODE" != minimal-universal ]]; then select_reality_sni; fi
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REMOTE_SCRIPT="$SCRIPT_DIR/remote_install.sh"
[[ -r "$REMOTE_SCRIPT" ]] || die "missing reviewed remote installer: $REMOTE_SCRIPT"

SSH_OPTS=(-p "$SSH_PORT" -o BatchMode=no -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=3)
SCP_OPTS=(-P "$SSH_PORT" -o BatchMode=no -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=3)
if ((ACCEPT_NEW)); then
  SSH_OPTS+=(-o StrictHostKeyChecking=accept-new)
  SCP_OPTS+=(-o StrictHostKeyChecking=accept-new)
else
  SSH_OPTS+=(-o StrictHostKeyChecking=yes)
  SCP_OPTS+=(-o StrictHostKeyChecking=yes)
fi
KNOWN_HOSTS_TMP=''
SSHPASS_PID=''
cleanup() {
  unset SSHPASS 2>/dev/null || true
  if [[ -n "$SSHPASS_PID" ]]; then kill "$SSHPASS_PID" 2>/dev/null || true; fi
  if [[ -n "$KNOWN_HOSTS_TMP" ]]; then rm -f "$KNOWN_HOSTS_TMP"; fi
}
trap cleanup EXIT

if [[ -n "$HOST_KEY_FINGERPRINT" ]]; then
  command -v ssh-keyscan >/dev/null || die 'ssh-keyscan is required for fingerprint verification'
  command -v ssh-keygen >/dev/null || die 'ssh-keygen is required for fingerprint verification'
  KNOWN_HOSTS_TMP=$(mktemp)
  chmod 600 "$KNOWN_HOSTS_TMP"
  ssh-keyscan -T 10 -p "$SSH_PORT" "$HOST" >"$KNOWN_HOSTS_TMP" 2>/dev/null || die 'could not read SSH host key for fingerprint verification'
  ssh-keygen -lf "$KNOWN_HOSTS_TMP" | awk '{print $2}' | grep -Fxq "$HOST_KEY_FINGERPRINT" || die 'SSH host-key fingerprint does not match provider-console value'
  SSH_OPTS+=(-o UserKnownHostsFile="$KNOWN_HOSTS_TMP" -o StrictHostKeyChecking=yes)
  SCP_OPTS+=(-o UserKnownHostsFile="$KNOWN_HOSTS_TMP" -o StrictHostKeyChecking=yes)
fi
if [[ -n "$IDENTITY" ]]; then
  SSH_OPTS+=(-i "$IDENTITY" -o IdentitiesOnly=yes)
  SCP_OPTS+=(-i "$IDENTITY" -o IdentitiesOnly=yes)
fi

if ((PASSWORD_STDIN)); then
  [[ -z "$IDENTITY" ]] || die 'choose either --identity or --password-stdin, not both'
  if [[ -t 0 ]]; then
    read -r -s -p 'SSH password: ' SSHPASS
    printf '\n' >&2
  else
    IFS= read -r SSHPASS || true
  fi
  [[ -n "${SSHPASS:-}" ]] || die 'empty SSH password'
  export SSHPASS
  if command -v sshpass >/dev/null; then
    SSH_RUN=(sshpass -e ssh)
    SCP_RUN=(sshpass -e scp)
  elif command -v expect >/dev/null; then
    EXPECT_WRAPPER="$SCRIPT_DIR/password_ssh.expect"
    [[ -x "$EXPECT_WRAPPER" ]] || die "password expect wrapper is not executable: $EXPECT_WRAPPER"
    SSH_RUN=("$EXPECT_WRAPPER" ssh)
    SCP_RUN=("$EXPECT_WRAPPER" scp)
  else
    die 'password mode requires sshpass or expect; neither is installed locally'
  fi
else
  SSH_RUN=(ssh)
  SCP_RUN=(scp)
fi

TARGET_HOST="$HOST"
if [[ "$HOST" == *:* && "$HOST" != \[*\] ]]; then TARGET_HOST="[$HOST]"; fi
TARGET="$USER@$TARGET_HOST"
REMOTE_TMP="/tmp/deploy-secure-vps-proxy.${$}.sh"
run_ssh() { "${SSH_RUN[@]}" "${SSH_OPTS[@]}" "$TARGET" "$@"; }
run_scp() { "${SCP_RUN[@]}" "${SCP_OPTS[@]}" "$@"; }

log "Uploading only the reviewed installer to $TARGET (no changes yet)"
run_scp "$REMOTE_SCRIPT" "$TARGET:$REMOTE_TMP"
run_ssh "chmod 700 '$REMOTE_TMP'; '$REMOTE_TMP' --preflight --server '$HOST' --node-name '$NODE_NAME' --mode '$MODE' --domain '${DOMAIN:-}' --acme-email '${ACME_EMAIL:-}' --reality-sni '${REALITY_SNI:-}'; rc=\$?; rm -f '$REMOTE_TMP'; exit \$rc"

if ((APPLY)); then
  log 'Preflight passed. Apply was explicitly requested; starting the reviewed installer.'
  run_scp "$REMOTE_SCRIPT" "$TARGET:$REMOTE_TMP"
  run_ssh "chmod 700 '$REMOTE_TMP'; '$REMOTE_TMP' --apply --server '$HOST' --node-name '$NODE_NAME' --mode '$MODE' --domain '$DOMAIN' --acme-email '$ACME_EMAIL' --reality-sni '${REALITY_SNI:-}'; rc=\$?; rm -f '$REMOTE_TMP'; exit \$rc"
  mkdir -p "$OUTPUT_DIR"
  chmod 700 "$OUTPUT_DIR"
  run_scp "$TARGET:/etc/sing-box/client-result.json" "$OUTPUT_DIR/client-result.json"
  chmod 600 "$OUTPUT_DIR/client-result.json"
  python3 "$SCRIPT_DIR/../scripts/render_client_configs.py" "$OUTPUT_DIR/client-result.json" --output-dir "$OUTPUT_DIR/configs"
  log "Private client files written to $OUTPUT_DIR/configs (mode 0600)."
else
  log 'Read-only preflight complete. Review the plan, then rerun with --apply only after explicit confirmation.'
fi
