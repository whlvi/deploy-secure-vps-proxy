#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE="$ROOT/skills/deploy-secure-vps-proxy"
TARGET="${CODEX_HOME:-$HOME/.codex}/skills/deploy-secure-vps-proxy"
REPLACE=0
STAGE=''
BACKUP=''
INSTALLED=0

cleanup() {
  if [[ -n "$STAGE" && -d "$STAGE" ]]; then
    rm -rf -- "$STAGE"
  fi
  if ((INSTALLED == 0)) && [[ -n "$BACKUP" && -e "$BACKUP" && ! -e "$TARGET" ]]; then
    mv -- "$BACKUP" "$TARGET"
    printf 'Installation failed; restored %s\n' "$TARGET" >&2
  fi
}

trap cleanup EXIT INT TERM

usage() {
  printf 'Usage: %s [--replace] [--target ABSOLUTE_PATH]\n' "$0"
}

while (($#)); do
  case "$1" in
    --replace) REPLACE=1; shift ;;
    --target) TARGET="${2:?missing value for --target}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ "$TARGET" = /* ]] || { printf '%s\n' '--target must be absolute' >&2; exit 2; }
[[ -f "$SOURCE/SKILL.md" ]] || { printf 'Missing skill source: %s\n' "$SOURCE" >&2; exit 1; }

if [[ -e "$TARGET" ]]; then
  if ((REPLACE == 0)); then
    printf 'Target already exists: %s\nRerun with --replace to back it up and install.\n' "$TARGET" >&2
    exit 1
  fi
fi

mkdir -p "$(dirname -- "$TARGET")"
STAGE=$(mktemp -d "$(dirname -- "$TARGET")/.deploy-secure-vps-proxy.install.XXXXXX")
if command -v rsync >/dev/null 2>&1; then
  rsync -a --delete "$SOURCE/" "$STAGE/"
else
  cp -R "$SOURCE/." "$STAGE/"
fi
[[ -f "$STAGE/SKILL.md" ]] || { printf '%s\n' 'Staged skill is incomplete' >&2; exit 1; }
find "$STAGE/scripts" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.expect' \) -exec chmod 0750 {} +

if [[ -e "$TARGET" ]]; then
  BACKUP="${TARGET}.backup-$(date +%Y%m%d-%H%M%S)"
  mv -- "$TARGET" "$BACKUP"
  printf 'Existing skill backed up to %s\n' "$BACKUP"
fi

mv -- "$STAGE" "$TARGET"
STAGE=''
INSTALLED=1
trap - EXIT INT TERM
printf 'Installed deploy-secure-vps-proxy at %s\n' "$TARGET"
