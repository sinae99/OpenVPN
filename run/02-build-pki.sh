#!/usr/bin/env bash
# Step 2–8: create CA workspace, build PKI, first client cert, DH, ta.key.
# Resumable — re-run safely if a previous step failed mid-way.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

export EASYRSA_BATCH=1
ensure_ca_ownership

if [[ ! -x "${CA_DIR}/easyrsa" ]]; then
  log "Creating CA workspace at ${CA_DIR}..."
  mkdir -p "${CA_DIR}"
  cp -r /usr/share/easy-rsa/* "${CA_DIR}/"
fi

cd "${CA_DIR}"

# Previous sudo run may have left a broken pki/ (exists but missing private/)
if [[ -d pki ]] && [[ ! -d pki/private ]]; then
  if [[ -f pki/ca.crt ]]; then
    die "PKI is corrupted (missing private/ but CA exists). Inspect ${CA_DIR}/pki or remove it manually."
  fi
  log "Incomplete PKI detected (missing private/) — re-initializing..."
  rm -rf pki
fi

if [[ ! -d pki ]]; then
  log "Initializing PKI..."
  ./easyrsa init-pki
fi

if [[ ! -f pki/ca.crt ]]; then
  log "Building Certificate Authority..."
  EASYRSA_REQ_CN="${CA_CN}" ./easyrsa build-ca nopass
else
  log "CA already exists — skipping"
fi

if [[ ! -f "pki/issued/${SERVER_CERT_NAME}.crt" ]]; then
  log "Building server certificate (${SERVER_CERT_NAME})..."
  ./easyrsa build-server-full "${SERVER_CERT_NAME}" nopass
else
  log "Server certificate already exists — skipping"
fi

if [[ ! -f "pki/issued/${FIRST_CLIENT_NAME}.crt" ]]; then
  log "Building first client certificate (${FIRST_CLIENT_NAME})..."
  ./easyrsa build-client-full "${FIRST_CLIENT_NAME}" nopass
else
  log "Client certificate '${FIRST_CLIENT_NAME}' already exists — skipping"
fi

if [[ ! -f pki/dh.pem ]]; then
  log "Generating Diffie-Hellman parameters (may take a minute)..."
  ./easyrsa gen-dh
else
  log "DH parameters already exist — skipping"
fi

if [[ ! -f ta.key ]]; then
  log "Generating TLS authentication key..."
  openvpn --genkey secret ta.key
else
  log "TLS auth key already exists — skipping"
fi

ensure_ca_ownership
log "PKI ready at ${CA_DIR}"
