#!/usr/bin/env bash
# Makes the certificate the app is signed with, once per Mac that builds it. macOS asks for the
# login password, since the certificate is trusted for signing code from then on.
# With the same identity in every build, macOS keeps the app's Keychain access and permissions.
set -euo pipefail
NAME="Matter Moka Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "The identity \"$NAME\" is there already. Replacing it would make macOS ask for everything again." >&2
  exit 1
fi
FOLDER="$(mktemp -d)"
trap 'rm -r "$FOLDER"' EXIT
PASSWORD="$(openssl rand -hex 24)"
openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,digitalSignature,keyCertSign" \
  -addext "extendedKeyUsage=codeSigning" -keyout "$FOLDER/key.pem" -out "$FOLDER/certificate.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$FOLDER/key.pem" -in "$FOLDER/certificate.pem" -out "$FOLDER/identity.p12" -passout "pass:$PASSWORD"
security import "$FOLDER/identity.p12" -k "$KEYCHAIN" -f pkcs12 -P "$PASSWORD" -T /usr/bin/codesign >/dev/null
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$FOLDER/certificate.pem"
echo "Made \"$NAME\". Keep a copy of it: Keychain Access, My Certificates, Export."
