#!/usr/bin/env bash
# Build a client .ovpn profile from existing PKI files.
# Usage: ./make-client.sh <client-name> [output-dir]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

CLIENT="${1:-}"
OUT_DIR="${2:-${CA_DIR}}"

[[ -n "${CLIENT}" ]] || die "Usage: $0 <client-name> [output-dir]"

CERT="${CA_DIR}/pki/issued/${CLIENT}.crt"
KEY="${CA_DIR}/pki/private/${CLIENT}.key"
[[ -f "${CERT}" ]] || die "Client cert not found: ${CERT} (run add-client.sh first?)"
[[ -f "${KEY}" ]]  || die "Client key not found: ${KEY}"

OUT_FILE="${OUT_DIR}/${CLIENT}.ovpn"
mkdir -p "${OUT_DIR}"

{
  cat <<EOF
client
dev tun
proto ${OPENVPN_PROTO}
remote ${SERVER_IP} ${OPENVPN_PORT}
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher ${OPENVPN_CIPHER}
verb 3
key-direction 1
EOF
  echo "<ca>";       cat "${CA_DIR}/pki/ca.crt"; echo "</ca>"
  echo "<cert>";     cat "${CERT}";               echo "</cert>"
  echo "<key>";      cat "${KEY}";                echo "</key>"
  echo "<tls-auth>"; cat "${CA_DIR}/ta.key";     echo "</tls-auth>"
} > "${OUT_FILE}"

chmod 600 "${OUT_FILE}"
log "Created ${OUT_FILE}"
