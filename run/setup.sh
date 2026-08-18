#!/usr/bin/env bash
# Full OpenVPN setup from scratch.
# Run on the server: sudo ./setup.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

log "OpenVPN full setup — starting"
log "Config: ${SCRIPT_DIR}/config.env"
log "VPN ${VPN_CIDR} | Cloud: ${CLOUD_NETWORKS} | Split tunnel: ${SPLIT_TUNNEL}"
echo

"${SCRIPT_DIR}/00-configure-apt-iran.sh"
echo
"${SCRIPT_DIR}/01-install-packages.sh"
echo
run_as_ca_owner "${SCRIPT_DIR}/02-build-pki.sh"
echo
"${SCRIPT_DIR}/03-configure-server.sh"
echo
"${SCRIPT_DIR}/04-fix-cloud-routing.sh"
echo
run_as_ca_owner "${SCRIPT_DIR}/make-client.sh" "${FIRST_CLIENT_NAME}"
echo
"${SCRIPT_DIR}/verify.sh"
echo
log "Setup complete."
log "Client profile: ${CA_DIR}/${FIRST_CLIENT_NAME}.ovpn"
log "Download: scp ${SUDO_USER:-user}@${SERVER_IP}:${CA_DIR}/${FIRST_CLIENT_NAME}.ovpn ."
log "Add users: ${SCRIPT_DIR}/add-client.sh <name>"
