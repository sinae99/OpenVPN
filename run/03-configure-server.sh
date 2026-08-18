#!/usr/bin/env bash
# Step 9–17: install keys, server.conf, forwarding, NAT, firewall, start service.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
need_root

[[ -d "${CA_DIR}/pki" ]] || die "PKI not found. Run ./02-build-pki.sh first."

IFACE="$(wan_iface)"
log "Using WAN interface: ${IFACE}"

log "Installing runtime keys to ${OPENVPN_SERVER_DIR}..."
mkdir -p "${OPENVPN_SERVER_DIR}" "${OPENVPN_LOG_DIR}"
cp "${CA_DIR}/pki/ca.crt"                    "${OPENVPN_SERVER_DIR}/"
cp "${CA_DIR}/pki/issued/${SERVER_CERT_NAME}.crt" "${OPENVPN_SERVER_DIR}/server.crt"
cp "${CA_DIR}/pki/private/${SERVER_CERT_NAME}.key" "${OPENVPN_SERVER_DIR}/server.key"
cp "${CA_DIR}/pki/dh.pem"                    "${OPENVPN_SERVER_DIR}/"
cp "${CA_DIR}/ta.key"                        "${OPENVPN_SERVER_DIR}/"
chmod 600 "${OPENVPN_SERVER_DIR}/server.key" "${OPENVPN_SERVER_DIR}/ta.key"

log "Installing server.conf from template..."
cp "${SCRIPT_DIR}/server.conf" "${OPENVPN_SERVER_DIR}/server.conf"
sed -i "s|^port .*|port ${OPENVPN_PORT}|" "${OPENVPN_SERVER_DIR}/server.conf"
sed -i "s|^proto .*|proto ${OPENVPN_PROTO}|" "${OPENVPN_SERVER_DIR}/server.conf"
sed -i "s|^server .*|server ${VPN_SUBNET} ${VPN_NETMASK}|" "${OPENVPN_SERVER_DIR}/server.conf"
sed -i "s|^cipher .*|cipher ${OPENVPN_CIPHER}|" "${OPENVPN_SERVER_DIR}/server.conf"
sed -i "s|^push \"dhcp-option DNS .*|push \"dhcp-option DNS ${OPENVPN_DNS}\"|" "${OPENVPN_SERVER_DIR}/server.conf"

log "Enabling IP forwarding..."
echo 'net.ipv4.ip_forward = 1' > /etc/sysctl.d/99-openvpn.conf
sysctl --system >/dev/null

log "Configuring NAT..."
iptables -t nat -D POSTROUTING -s "${LEGACY_VPN_CIDR}" -o "${IFACE}" -j MASQUERADE 2>/dev/null || true
ensure_nat_rule "${IFACE}"

log "Allowing ${OPENVPN_PORT}/${OPENVPN_PROTO} through UFW (if active)..."
if command -v ufw >/dev/null 2>&1; then
  ufw allow "${OPENVPN_PORT}/${OPENVPN_PROTO}" || true
fi

log "Persisting iptables rules..."
DEBIAN_FRONTEND=noninteractive apt-get install -y iptables-persistent
netfilter-persistent save

log "Starting OpenVPN..."
systemctl enable openvpn-server@server
systemctl restart openvpn-server@server

log "Server configured and running."
