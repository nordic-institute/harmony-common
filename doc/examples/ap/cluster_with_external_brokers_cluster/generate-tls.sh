#!/usr/bin/env bash
set -euo pipefail

readonly PASSWORD="changeme"
readonly CERTS_DIR="./certs"
readonly CONFIG_ENV_FILE="./.env"

readonly ALIAS="harmony-ap"
readonly KEY_FILE="${CERTS_DIR}/${ALIAS}-tls.key"
readonly CRT_FILE="${CERTS_DIR}/${ALIAS}-tls.crt"
readonly KEYSTORE_FILE="${CERTS_DIR}/${ALIAS}-tls-keystore.p12"

readonly BROKER="harmony-broker"
readonly BROKER_NAMES="DNS:${BROKER}-gandalf,DNS:${BROKER}-frodo"
readonly BROKER_CA_KEY_FILE="${CERTS_DIR}/broker-ca.key"
readonly BROKER_CA_CRT_FILE="${CERTS_DIR}/broker-ca.crt"
readonly BROKER_KEY_FILE="${CERTS_DIR}/${BROKER}.key"
readonly BROKER_CSR_FILE="${CERTS_DIR}/${BROKER}.csr"
readonly BROKER_EXT_FILE="${CERTS_DIR}/${BROKER}.ext"
readonly BROKER_CRT_FILE="${CERTS_DIR}/${BROKER}.crt"
readonly BROKER_KEYSTORE_FILE="${CERTS_DIR}/${BROKER}.p12"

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

# Generates the certificate authority the nodes trust for the brokers
openssl genpkey \
  -algorithm RSA \
  -pkeyopt rsa_keygen_bits:3072 \
  -out "${BROKER_CA_KEY_FILE}"
openssl req \
  -new -x509 \
  -key "${BROKER_CA_KEY_FILE}" \
  -days 3650 \
  -subj "/CN=${BROKER}-ca" \
  -out "${BROKER_CA_CRT_FILE}"
# Each node reads this certificate as its service user, whatever the umask
chmod 644 "${BROKER_CA_CRT_FILE}"

# Generates the brokers' certificate for both names, signed by that authority
openssl genpkey \
  -algorithm RSA \
  -pkeyopt rsa_keygen_bits:3072 \
  -out "${BROKER_KEY_FILE}"
openssl req \
  -new \
  -key "${BROKER_KEY_FILE}" \
  -subj "/CN=${BROKER}" \
  -out "${BROKER_CSR_FILE}"
printf 'subjectAltName=%s\n' "${BROKER_NAMES}" > "${BROKER_EXT_FILE}"
openssl x509 \
  -req \
  -in "${BROKER_CSR_FILE}" \
  -CA "${BROKER_CA_CRT_FILE}" \
  -CAkey "${BROKER_CA_KEY_FILE}" \
  -CAcreateserial \
  -days 3650 \
  -extfile "${BROKER_EXT_FILE}" \
  -out "${BROKER_CRT_FILE}"

# Generates the PKCS12 keystore both brokers serve their two channels with
openssl pkcs12 -export \
  -inkey "${BROKER_KEY_FILE}" \
  -in    "${BROKER_CRT_FILE}" \
  -name  "${BROKER}" \
  -passout pass:"${PASSWORD}" \
  -out   "${BROKER_KEYSTORE_FILE}"

echo "Done"
