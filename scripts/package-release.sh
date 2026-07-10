#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
VERSION=$(tr -d '[:space:]' <"$ROOT/VERSION")
DIST="$ROOT/dist"

"$ROOT/scripts/validate.sh"
mkdir -p "$DIST"
rm -f "$DIST/deploy-secure-vps-proxy-$VERSION.tar.gz" "$DIST/deploy-secure-vps-proxy-skill-$VERSION.tar.gz"
rm -f "$DIST/SHA256SUMS"
tar -czf "$DIST/deploy-secure-vps-proxy-$VERSION.tar.gz" \
  --exclude='.git' --exclude='dist' -C "$ROOT" .
tar -czf "$DIST/deploy-secure-vps-proxy-skill-$VERSION.tar.gz" \
  -C "$ROOT/skills" deploy-secure-vps-proxy
(cd "$DIST" && shasum -a 256 \
  "deploy-secure-vps-proxy-$VERSION.tar.gz" \
  "deploy-secure-vps-proxy-skill-$VERSION.tar.gz" >SHA256SUMS)
printf 'Created:\n%s\n%s\n%s\n' \
  "$DIST/deploy-secure-vps-proxy-$VERSION.tar.gz" \
  "$DIST/deploy-secure-vps-proxy-skill-$VERSION.tar.gz" \
  "$DIST/SHA256SUMS"
