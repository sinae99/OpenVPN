#!/usr/bin/env bash
# Health checks for the OpenVPN server.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

IFACE="$(wan_iface 2>/dev/null || true)"
FAIL=0

check() {
  local label="$1"
  shift
  if "$@"; then
    printf '  OK  %s\n' "${label}"
  else
    printf '  FAIL  %s\n' "${label}"
    FAIL=1
  fi
}

log "Running health checks..."
echo

check "openvpn-server@server is active" \
  systemctl is-active --quiet openvpn-server@server

check "listening on UDP ${OPENVPN_PORT}" \
  ss -lunp | grep -q ":${OPENVPN_PORT} "

check "tun0 interface exists" \
  ip link show tun0 >/dev/null 2>&1

check "tun0 has VPN IP (${VPN_SUBNET%.*}.1)" \
  ip -4 addr show tun0 | grep -q "inet ${VPN_SUBNET%.*}.1/"

check "no subnet collision on tun0 (not ${LEGACY_VPN_CIDR})" \
  ! ip -4 addr show tun0 | grep -q "inet ${LEGACY_VPN_CIDR%.*}."

check "IP forwarding enabled" \
  [[ "$(cat /proc/sys/net/ipv4/ip_forward)" == "1" ]]

if [[ -n "${IFACE}" ]]; then
  check "NAT MASQUERADE rule present (${VPN_CIDR} -> ${IFACE})" \
    iptables -t nat -C POSTROUTING -s "${VPN_CIDR}" -o "${IFACE}" -j MASQUERADE 2>/dev/null
else
  printf '  SKIP  NAT check (WAN_IFACE not set / not detected)\n'
fi

echo
if [[ "${FAIL}" -eq 0 ]]; then
  log "All checks passed."
else
  log "Some checks failed. See docs/04-troubleshooting.md"
  exit 1
fi
