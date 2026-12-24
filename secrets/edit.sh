#!/usr/bin/env bash
# Create or edit an encrypted secret:      ./edit.sh ntfy-auth.env.age
# Re-encrypt after changing recipients:    ./edit.sh -r ntfy-auth.env.age
#
# Decrypts to a private temp file in $XDG_RUNTIME_DIR (RAM), opens $EDITOR,
# re-encrypts to every recipient, then deletes the plain copy.
#   Recipients: ../hosts/surface.pub (Surface) and recipients/*.pub (the hub).
#   Identity:   $AGE_IDENTITY, else ~/.ssh/colmena if present, else ~/.ssh/surface.
# Run from `nix develop` (needs age).
set -euo pipefail

cd "$(dirname "$0")"
rekey=0
if [ "${1:-}" = "-r" ]; then rekey=1; shift; fi
secret=${1:?usage: ./edit.sh [-r] <name>.age}
case $secret in *.age) ;; *) echo "secret name must end in .age" >&2; exit 1 ;; esac

identity=${AGE_IDENTITY:-}
if [ -z "$identity" ]; then
  if [ -f "$HOME/.ssh/colmena" ]; then identity=$HOME/.ssh/colmena; else identity=$HOME/.ssh/surface; fi
fi

recipients=(-R ../hosts/surface.pub)
for key in recipients/*.pub; do
  [ -e "$key" ] && recipients+=(-R "$key")
done

umask 077
tmp=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/secret.XXXXXX")
trap 'rm -f "$tmp"' EXIT

if [ -f "$secret" ]; then
  age -d -i "$identity" -o "$tmp" "$secret"
elif [ "$rekey" = 1 ]; then
  echo "$secret does not exist" >&2; exit 1
fi

if [ "$rekey" = 0 ]; then
  before=$(sha256sum "$tmp")
  "${EDITOR:-nano}" "$tmp"
  if [ -f "$secret" ] && [ "$before" = "$(sha256sum "$tmp")" ]; then
    echo "No changes."
    exit 0
  fi
fi

age -e "${recipients[@]}" -o "$secret.new" "$tmp"
mv "$secret.new" "$secret"
echo "Encrypted $secret for $(( ${#recipients[@]} / 2 )) key(s). Remember: git add $secret"
