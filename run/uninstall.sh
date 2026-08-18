#!/usr/bin/env bash
# Remove OpenVPN server install. Run: sudo ./uninstall.sh [--purge]
#   --purge  also deletes PKI workspace (~/openvpn-ca) and client .ovpn files
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
need_root

PURGE=0
for arg in "$@"; do
  [[ "${arg}" == "--purge" ]] && PURGE=1
done

log "Stopping OpenVPN..."
systemctl stop openvpn-server@server 2>/dev/null || true
systemctl disable openvpn-server@server 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

log "Removing OpenVPN config and logs..."
rm -rf "${OPENVPN_SERVER_DIR}"
rm -rf /etc/openvpn/client 2>/dev/null || true
rm -rf "${OPENVPN_LOG_DIR}"
rm -f /etc/sysctl.d/99-openvpn.conf
sysctl --system >/dev/null 2>&1 || true

log "Removing iptables NAT rules (VPN subnets)..."
WAN="$(detect_wan_iface 2>/dev/null || true)"
for cidr in "${VPN_CIDR}" "${LEGACY_VPN_CIDR}"; do
  for iface in ${WAN} ens3 ens7; do
    [[ -n "${iface}" ]] || continue
    while iptables -t nat -C POSTROUTING -s "${cidr}" -o "${iface}" -j MASQUERADE 2>/dev/null; do
      iptables -t nat -D POSTROUTING -s "${cidr}" -o "${iface}" -j MASQUERADE
      log "  removed NAT ${cidr} -> ${iface}"
    done
  done
done

log "Removing iptables FORWARD rules (tun0)..."
for iface in ${WAN} ${CLOUD_IFACES}; do
  [[ -n "${iface}" ]] || continue
  while iptables -C FORWARD -i tun0 -o "${iface}" -j ACCEPT 2>/dev/null; do
    iptables -D FORWARD -i tun0 -o "${iface}" -j ACCEPT
  done
  while iptables -C FORWARD -i "${iface}" -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null; do
    iptables -D FORWARD -i "${iface}" -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT
  done
done

if command -v ufw >/dev/null 2>&1; then
  ufw delete allow "${OPENVPN_PORT}/${OPENVPN_PROTO}" 2>/dev/null || true
fi

if command -v netfilter-persistent >/dev/null 2>&1; then
  netfilter-persistent save 2>/dev/null || true
fi

if [[ "${PURGE}" -eq 1 ]]; then
  log "Purging PKI workspace and client profiles..."
  # Resolve CA_DIR for the invoking user when run via sudo
  local_ca="${CA_DIR}"
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    local_ca="$(getent passwd "${SUDO_USER}" | cut -d: -f6)/openvpn-ca"
  fi
  rm -rf "${local_ca}"
  find /root /home -maxdepth 3 -name '*.ovpn' -delete 2>/dev/null || true
  log "Removed ${local_ca}"
else
  log "PKI kept at ${CA_DIR} (use --purge to delete)"
fi

log "Uninstall complete."
if [[ "${PURGE}" -eq 0 ]]; then
  log "Fresh install: sudo ./uninstall.sh --purge && sudo ./setup.sh"
fi
