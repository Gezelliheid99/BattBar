#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="BattBar Local Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Check idempotency: never regenerate if the certificate already exists in login keychain.
EXISTING_SHA1="$(security find-certificate -c "$CERT_NAME" -Z "$KEYCHAIN" 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}' || true)"
if [ -n "$EXISTING_SHA1" ]; then
  echo "Certificate '$CERT_NAME' already exists in $KEYCHAIN."
  echo "SHA-1 fingerprint: $EXISTING_SHA1"
  if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "$CERT_NAME"; then
    echo "Status: Ready to sign (trusted for Code Signing)."
  else
    echo "Status: Exists, but not yet trusted for Code Signing."
    echo ""
    echo "One-time Keychain Access steps:"
    echo "  1. Open Keychain Access (钥匙串访问) -> 登录 -> 我的证书"
    echo "  2. Double-click '$CERT_NAME'"
    echo "  3. Expand '信任 (Trust)'"
    echo "  4. Set '代码签名 (Code Signing)' to '始终信任 (Always Trust)'"
    echo "  5. Close the window and enter your macOS password to save."
  fi
  exit 0
fi

TMPDIR_WORK="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_WORK"' EXIT

CONF="$TMPDIR_WORK/openssl.cnf"
KEY="$TMPDIR_WORK/dev.key"
CRT="$TMPDIR_WORK/dev.crt"
P12="$TMPDIR_WORK/dev.p12"
P12_PASS="$(openssl rand -hex 16)"

cat > "$CONF" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no

[dn]
CN = $CERT_NAME

[ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

echo "==> Generating 10-year self-signed Code Signing certificate: $CERT_NAME..."
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$KEY" \
  -out "$CRT" \
  -days 3650 \
  -config "$CONF" >/dev/null 2>&1

echo "==> Exporting PKCS#12 bundle..."
/usr/bin/openssl pkcs12 -export \
  -inkey "$KEY" \
  -in "$CRT" \
  -name "$CERT_NAME" \
  -out "$P12" \
  -passout "pass:$P12_PASS" >/dev/null 2>&1

echo "==> Importing into $KEYCHAIN..."
security import "$P12" \
  -k "$KEYCHAIN" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign \
  -T /usr/bin/security >/dev/null

SHA1="$(security find-certificate -c "$CERT_NAME" -Z "$KEYCHAIN" 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}' || true)"
echo "Imported '$CERT_NAME' (SHA-1: ${SHA1:-unknown})."

if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "$CERT_NAME"; then
  echo "Status: Ready to sign."
else
  echo "Status: Imported, waiting for one-time user trust approval."
  echo ""
  echo "One-time Keychain Access steps:"
  echo "  1. Open Keychain Access (钥匙串访问) -> 登录 -> 我的证书"
  echo "  2. Double-click '$CERT_NAME'"
  echo "  3. Expand '信任 (Trust)'"
  echo "  4. Set '代码签名 (Code Signing)' to '始终信任 (Always Trust)'"
  echo "  5. Close the window and enter your macOS password to save."
  echo ""
  echo "Then verify with: security find-identity -v -p codesigning"
fi
