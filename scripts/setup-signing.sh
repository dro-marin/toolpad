#!/bin/zsh
# One-time setup: create a local self-signed "Toolpad Local Signing" code-signing identity in
# the login keychain and trust it for code signing only. With a stable identity macOS sees
# the same app after every rebuild, so Accessibility permission survives.
# This is a local certificate, not an Apple Developer identity. Safe to run again.
set -euo pipefail

IDENTITY="Toolpad Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
OPENSSL="/opt/homebrew/bin/openssl"
[[ -x "$OPENSSL" ]] || OPENSSL="/usr/bin/openssl"

has_identity() { security find-identity "$@" -p codesigning "$KEYCHAIN" 2>/dev/null | grep -qF "\"$IDENTITY\""; }

if has_identity -v; then
    echo "Identity \"$IDENTITY\" is ready."
    exit 0
fi

# The private key is on disk only while this script runs, whichever way it ends.
umask 077
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
trap 'exit 1' INT TERM HUP

if ! has_identity; then
    cat > "$WORK/openssl.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no

[dn]
CN = Toolpad Local Signing
O = Toolpad Local

[v3]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
    "$OPENSSL" req -x509 -newkey rsa:2048 -nodes -keyout "$WORK/key.pem" -out "$WORK/cert.pem" \
        -days 3650 -config "$WORK/openssl.cnf" 2>/dev/null
    PASS=$("$OPENSSL" rand -hex 16)
    P12_ARGS=(-export)
    if "$OPENSSL" pkcs12 -help 2>&1 | grep -q -- '-legacy'; then
        P12_ARGS+=(-legacy)
    else
        P12_ARGS+=(-certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1)
    fi
    "$OPENSSL" pkcs12 "${P12_ARGS[@]}" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
        -name "$IDENTITY" -passout "pass:$PASS" -out "$WORK/identity.p12"
    # -x: the key can sign from the keychain but cannot be copied out of it.
    security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASS" -x -T /usr/bin/codesign
fi

# An earlier run may have stopped here, for example at a cancelled password prompt.
security find-certificate -c "$IDENTITY" -p "$KEYCHAIN" > "$WORK/cert.pem"
echo "macOS now asks for your password to trust this certificate for code signing."
if ! security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$WORK/cert.pem" || ! has_identity -v; then
    echo "The certificate is not trusted yet. Run this script again to finish." >&2
    exit 1
fi
echo "Setup complete: rebuilds with ./scripts/build.sh keep one Accessibility identity."
