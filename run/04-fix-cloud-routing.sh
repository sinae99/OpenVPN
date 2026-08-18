#!/usr/bin/env bash
# Step 4: cloud private network routes + forwarding (fixes subnet overlap).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
need_root

CONF="${OPENVPN_SERVER_DIR}/server.conf"
[[ -f "${CONF}" ]] || die "Missing ${CONF} — run 03-configure-server.sh first"

log "VPN subnet → ${VPN_CIDR}"
log "Cloud networks → ${CLOUD_NETWORKS}"
log "Cloud interfaces → ${CLOUD_IFACES}"

# --- 1. Ensure correct VPN subnet (never overlap cloud) ---
if grep -qE '^server ' "${CONF}"; then
  sed -i "s|^server .*|server ${VPN_SUBNET} ${VPN_NETMASK}|" "${CONF}"
else
  die "No 'server' line in ${CONF}"
fi

# --- 2. Push routes for cloud networks ---
sed -i '/^push "route /d' "${CONF}"
for cidr in ${CLOUD_NETWORKS}; do
  net="${cidr%/*}"
  prefix="${cidr#*/}"
  case "${prefix}" in
    24) mask="255.255.255.0" ;;
    16) mask="255.255.0.0" ;;
    8)  mask="255.0.0.0" ;;
    *)  die "Unsupported prefix /${prefix} in ${cidr}" ;;
  esac
  log "  push route ${net} ${mask}"
  echo "push \"route ${net} ${mask}\"" >> "${CONF}"
done

# --- 3. Split tunnel vs full tunnel ---
if [[ "${SPLIT_TUNNEL}" == "1" ]]; then
  log "Split tunnel: cloud routes only (no redirect-gateway)"
  sed -i '/redirect-gateway/d' "${CONF}"
else
  log "Full tunnel: keeping redirect-gateway"
  if ! grep -q 'redirect-gateway' "${CONF}"; then
    echo 'push "redirect-gateway def1 bypass-dhcp"' >> "${CONF}"
  fi
fi

# --- 4. NAT: remove legacy overlapping subnet rule, ensure current VPN CIDR ---
WAN="$(wan_iface)"
iptables -t nat -D POSTROUTING -s "${LEGACY_VPN_CIDR}" -o "${WAN}" -j MASQUERADE 2>/dev/null || true
ensure_nat_rule "${WAN}"

# --- 5. FORWARD: tun0 ↔ cloud NICs ---
for iface in ${CLOUD_IFACES}; do
  if ! ip link show "${iface}" &>/dev/null; then
    log "  skip ${iface} (not found)"
    continue
  fi
  iptables -C FORWARD -i tun0 -o "${iface}" -j ACCEPT 2>/dev/null \
    || iptables -A FORWARD -i tun0 -o "${iface}" -j ACCEPT
  iptables -C FORWARD -i "${iface}" -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
    || iptables -A FORWARD -i "${iface}" -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT
  log "  forward tun0 <-> ${iface}"
done

if command -v netfilter-persistent >/dev/null 2>&1; then
  netfilter-persistent save
fi

log "Restarting OpenVPN..."
systemctl restart openvpn-server@server

log "Cloud routing configured. Reconnect VPN clients."
