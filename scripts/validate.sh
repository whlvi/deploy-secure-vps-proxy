#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SKILL="$ROOT/skills/deploy-secure-vps-proxy"

[[ -f "$SKILL/SKILL.md" ]] || { printf '%s\n' 'FAIL missing SKILL.md' >&2; exit 1; }
[[ -f "$ROOT/LICENSE" && -f "$SKILL/LICENSE" ]] || { printf '%s\n' 'FAIL missing Apache-2.0 license' >&2; exit 1; }
cmp -s "$ROOT/LICENSE" "$SKILL/LICENSE" || { printf '%s\n' 'FAIL repository and skill licenses differ' >&2; exit 1; }

while IFS= read -r file; do bash -n "$file"; done < <(find "$ROOT" -type f -name '*.sh' -not -path '*/.git/*' | sort)

python3 - "$SKILL/SKILL.md" <<'PY'
from pathlib import Path
import re, sys
text = Path(sys.argv[1]).read_text(encoding="utf-8")
parts = text.split("---", 2)
if len(parts) != 3:
    raise SystemExit("FAIL invalid SKILL.md frontmatter")
front = parts[1]
if not re.search(r"(?m)^name:\s*deploy-secure-vps-proxy\s*$", front):
    raise SystemExit("FAIL invalid skill name")
if not re.search(r"(?m)^description:\s*\S", front):
    raise SystemExit("FAIL missing description")
print("PASS skill frontmatter")
PY

python3 -m unittest discover -s "$ROOT/tests" -p 'test_*.py' -v

if command -v shellcheck >/dev/null 2>&1; then
  while IFS= read -r file; do shellcheck "$file"; done < <(find "$ROOT" -type f -name '*.sh' -not -path '*/.git/*' | sort)
else
  printf '%s\n' 'INFO shellcheck not installed; skipped'
fi

if grep -RIE --exclude-dir=.git -- '-----BEGIN ([A-Z ]+ )?PRIVATE KEY-----|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}' "$ROOT" >/dev/null; then
  printf '%s\n' 'FAIL possible committed secret or private key' >&2
  exit 1
fi

if grep -RIE -- 'StrictHostKeyChecking=no|UserKnownHostsFile=/dev/null|sshpass[[:space:]]+-p' "$SKILL/scripts" >/dev/null; then
  printf '%s\n' 'FAIL unsafe SSH option in executable scripts' >&2
  exit 1
fi

printf '%s\n' 'PASS package validation'
