#!/usr/bin/env bash
set -euo pipefail

readonly CERTS_DIR="./certs"

readonly ALIAS="harmony-smp"
readonly KEY_FILE="${CERTS_DIR}/${ALIAS}-tls.key"
readonly CRT_FILE="${CERTS_DIR}/${ALIAS}-tls.crt"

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

echo "Done"
