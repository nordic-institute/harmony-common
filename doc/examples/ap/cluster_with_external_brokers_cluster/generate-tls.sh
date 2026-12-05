#!/usr/bin/env bash
set -euo pipefail

readonly PASSWORD="changeme"
readonly CERTS_DIR="./certs"
readonly CONFIG_ENV_FILE="./.env"

readonly ALIAS="harmony-ap"
readonly KEY_FILE="${CERTS_DIR}/${ALIAS}-tls.key"
readonly CRT_FILE="${CERTS_DIR}/${ALIAS}-tls.crt"
readonly KEYSTORE_FILE="${CERTS_DIR}/${ALIAS}-tls-keystore.p12"

mkdir -p "${CERTS_DIR}"

# Generates private key
openssl genpkey \
  -algorithm RSA \
  -pkeyopt rsa_keygen_bits:3072 \
  -out "${KEY_FILE}"

# Generates self-signed certificate
openssl req \
  -new -x509 \
  -key "${KEY_FILE}" \
  -days 3650 \
  -subj "/CN=${ALIAS}" \
  -out "${CRT_FILE}"

# Generates PKCS12 keystore with the private key and certificate
openssl pkcs12 -export \
  -inkey "${KEY_FILE}" \
  -in    "${CRT_FILE}" \
  -name  "${ALIAS}" \
  -passout pass:"${PASSWORD}" \
  -out   "${KEYSTORE_FILE}"

keystore_b64="$(openssl base64 -in "${KEYSTORE_FILE}" -A)"
cat > "${CONFIG_ENV_FILE}" <<EOF
HARMONY_TLS_KEYSTORE_B64=${keystore_b64}
EOF

echo "Done"
