#!/usr/bin/env bash
# Incident 8: a secret is committed, then "removed". Uses a temporary local repo only.
set -uo pipefail
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
g() { git -C "$dir" -c user.name=test -c user.email=test@example.com "$@"; }
scan() {
  docker run --rm --user "$(id -u):$(id -g)" -v "$dir:/repo" \
    ghcr.io/gitleaks/gitleaks:v8.28.0 git /repo --redact --no-banner
}

g init -q
openssl genrsa -out "$dir/deploy_key" 2048 2>/dev/null
g add . && g commit -qm "add deploy key"
echo "== 1. scan after the leak"; scan
g rm -q deploy_key && g commit -qm "remove key"
echo "== 2. scan after deleting the file"; scan
