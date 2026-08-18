#!/usr/bin/env bash
# Revoke a client certificate and reload OpenVPN with updated CRL.
# Usage: sudo ./revoke-client.sh <client-name>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
need_root

CLIENT="${1:-}"
[[ -n "${CLIENT}" ]] || die "Usage: sudo $0 <client-name>"
[[ -d "${CA_DIR}/pki" ]] || die "PKI not found at ${CA_DIR}"

export EASYRSA_BATCH=1
cd "${CA_DIR}"

log "Revoking certificate for '${CLIENT}'..."
./easyrsa revoke "${CLIENT}" || die "Revoke failed (already revoked?)"

log "Regenerating CRL..."
./easyrsa gen-crl
cp pki/crl.pem "${OPENVPN_SERVER_DIR}/crl.pem"

CONF="${OPENVPN_SERVER_DIR}/server.conf"
if ! grep -q '^crl-verify crl.pem' "${CONF}"; then
  log "Enabling crl-verify in server.conf..."
  sed -i 's|^# crl-verify crl.pem|crl-verify crl.pem|' "${CONF}"
  grep -q '^crl-verify crl.pem' "${CONF}" || echo 'crl-verify crl.pem' >> "${CONF}"
fi

log "Restarting OpenVPN..."
systemctl restart openvpn-server@server
log "Client '${CLIENT}' revoked."
