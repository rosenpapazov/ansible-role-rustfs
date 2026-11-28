#!/bin/sh
# Vault password client for Molecule: a throwaway password per scenario run (never reuse it for anything real).
f="${MOLECULE_EPHEMERAL_DIRECTORY:?}/vault-pass"
if [ ! -s "$f" ]; then
  mkdir -p "$(dirname "$f")"
  (umask 077; head -c 24 /dev/urandom | base64 > "$f")
fi
cat "$f"
