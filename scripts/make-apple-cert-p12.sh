#!/usr/bin/env bash
set -euo pipefail

# Helper for generating an Apple Distribution certificate (.p12) on Linux
# without needing a Mac.
#
# Step 1 — Generate a private key + CSR to upload to developer.apple.com:
#   ./scripts/make-apple-cert-p12.sh csr ./apple-signing
#
# Step 2 — Upload ./apple-signing/apple_dist.csr at:
#   https://developer.apple.com/account/resources/certificates/add
#   Choose "Apple Distribution", download distribution.cer into ./apple-signing/
#
# Step 3 — Package the downloaded .cer + private key into a macOS-compatible .p12:
#   ./scripts/make-apple-cert-p12.sh p12 ./apple-signing ./apple-signing/distribution.cer

CMD="${1:-}"
OUT_DIR="${2:-./apple-signing}"

usage() {
  echo "Usage:" >&2
  echo "  $0 csr <output-dir>" >&2
  echo "  $0 p12 <output-dir> <path/to/distribution.cer>" >&2
  exit 1
}

if ! command -v openssl >/dev/null 2>&1; then
  echo "error: openssl is required" >&2
  exit 1
fi

case "$CMD" in
  csr)
    mkdir -p "$OUT_DIR"
    chmod 700 "$OUT_DIR"
    KEY_PATH="$OUT_DIR/apple_dist.key"
    CSR_PATH="$OUT_DIR/apple_dist.csr"
    if [[ -f "$KEY_PATH" ]]; then
      echo "error: $KEY_PATH already exists; refusing to overwrite." >&2
      exit 1
    fi
    openssl genrsa -out "$KEY_PATH" 2048
    chmod 600 "$KEY_PATH"
    openssl req -new -key "$KEY_PATH" -out "$CSR_PATH" -subj "/CN=Utreexod Apple Distribution"
    echo ""
    echo "Created:"
    echo "  Private key (keep secret!): $KEY_PATH"
    echo "  CSR to upload to Apple:     $CSR_PATH"
    echo ""
    echo "Next:"
    echo "  1. Open https://developer.apple.com/account/resources/certificates/add"
    echo "  2. Select 'Apple Distribution' and upload $CSR_PATH"
    echo "  3. Download distribution.cer and run:"
    echo "     $0 p12 $OUT_DIR /path/to/distribution.cer"
    ;;

  p12)
    CER_PATH="${3:-}"
    if [[ -z "$CER_PATH" || ! -f "$CER_PATH" ]]; then
      echo "error: distribution .cer file not found: $CER_PATH" >&2
      usage
    fi
    KEY_PATH="$OUT_DIR/apple_dist.key"
    if [[ ! -f "$KEY_PATH" ]]; then
      echo "error: private key not found at $KEY_PATH (run '$0 csr $OUT_DIR' first)" >&2
      exit 1
    fi
    PEM_PATH="$OUT_DIR/distribution.pem"
    P12_PATH="$OUT_DIR/distribution.p12"
    B64_PATH="$OUT_DIR/distribution.p12.base64"

    openssl x509 -inform der -in "$CER_PATH" -out "$PEM_PATH"

    read -r -s -p "Enter a password to protect distribution.p12 (save as IOS_DIST_CERT_PASSWORD): " P12_PASS
    echo ""
    if [[ -z "$P12_PASS" ]]; then
      echo "error: password cannot be empty" >&2
      exit 1
    fi

    # OpenSSL 3 defaults to AES-256-CBC/PBES2 ciphers that macOS security import
    # rejects unless -legacy is passed.
    LEGACY_FLAG=()
    if openssl pkcs12 -help 2>&1 | grep -q -- '-legacy'; then
      LEGACY_FLAG=(-legacy)
    fi

    openssl pkcs12 -export "${LEGACY_FLAG[@]}" \
      -out "$P12_PATH" \
      -inkey "$KEY_PATH" \
      -in "$PEM_PATH" \
      -passout "pass:$P12_PASS"
    chmod 600 "$P12_PATH"

    base64 -w 0 "$P12_PATH" > "$B64_PATH" 2>/dev/null || base64 "$P12_PATH" | tr -d '\n' > "$B64_PATH"
    chmod 600 "$B64_PATH"

    echo ""
    echo "Created:"
    echo "  PKCS#12 bundle:  $P12_PATH"
    echo "  Base64 secret:   $B64_PATH  (paste into GitHub Secret IOS_DIST_CERT_P12_BASE64)"
    echo ""
    echo "Do NOT commit $OUT_DIR to git!"
    ;;

  *)
    usage
    ;;
esac
