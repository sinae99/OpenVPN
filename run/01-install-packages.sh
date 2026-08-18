#!/usr/bin/env bash
# Step 1: install OpenVPN and Easy-RSA packages (no full system upgrade).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
need_root

log "Updating package index..."
apt-get update

log "Installing openvpn and easy-rsa (only these packages — no apt upgrade)..."
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends openvpn easy-rsa

log "Packages installed."
