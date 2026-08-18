#!/usr/bin/env bash
# Add a new VPN client: issue cert + build .ovpn profile.
# Usage: ./add-client.sh <client-name>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

CLIENT="${1:-}"
[[ -n "${CLIENT}" ]] || die "Usage: $0 <client-name>"

[[ -d "${CA_DIR}/pki" ]] || die "PKI not found at ${CA_DIR}. Run setup first."

export EASYRSA_BATCH=1
cd "${CA_DIR}"

if [[ -f "pki/issued/${CLIENT}.crt" ]]; then
  log "Certificate for '${CLIENT}' already exists — building .ovpn only"
else
  log "Issuing certificate for '${CLIENT}'..."
  ./easyrsa build-client-full "${CLIENT}" nopass
fi

"${SCRIPT_DIR}/make-client.sh" "${CLIENT}"
log "Client '${CLIENT}' ready. Deliver ${CA_DIR}/${CLIENT}.ovpn securely, then delete it from the server."
