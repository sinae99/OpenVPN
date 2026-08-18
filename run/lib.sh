#!/usr/bin/env bash
# Shared helpers for run/*.sh — source this, do not execute directly.
set -euo pipefail

RUN_DIR="$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)"
# shellcheck source=config.env
source "${RUN_DIR}/config.env"

# sudo ./setup.sh → keep PKI in the real user's home, not /root
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
  CA_DIR="$(getent passwd "${SUDO_USER}" | cut -d: -f6)/openvpn-ca"
fi

ensure_ca_ownership() {
  [[ -d "${CA_DIR}" ]] || return 0
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" && "$(id -un)" == "root" ]]; then
    chown -R "${SUDO_USER}:${SUDO_USER}" "${CA_DIR}"
    return 0
  fi
  if [[ -d "${CA_DIR}" && "$(stat -c '%U' "${CA_DIR}" 2>/dev/null)" == "root" && "$(id -un)" != "root" ]]; then
    die "CA workspace ${CA_DIR} is owned by root. Run: sudo chown -R $(id -un):$(id -gn) ${CA_DIR}"
  fi
}

run_as_ca_owner() {
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    sudo -u "${SUDO_USER}" "$@"
  else
    "$@"
  fi
}

log()  { printf '[openvpn] %s\n' "$*"; }
die()  { printf '[openvpn] ERROR: %s\n' "$*" >&2; exit 1; }
need_root() { [[ "${EUID:-$(id -u)}" -eq 0 ]] || die "Run as root or with sudo."; }

detect_wan_iface() {
  if [[ -n "${WAN_IFACE}" ]]; then
    echo "${WAN_IFACE}"
    return
  fi
  ip -4 route show default | awk '{print $5; exit}'
}

wan_iface() {
  local iface
  iface="$(detect_wan_iface)"
  [[ -n "${iface}" ]] || die "Could not detect WAN interface. Set WAN_IFACE in config.env"
  echo "${iface}"
}

ensure_nat_rule() {
  local iface="$1"
  if iptables -t nat -C POSTROUTING -s "${VPN_CIDR}" -o "${iface}" -j MASQUERADE 2>/dev/null; then
    log "NAT rule already present (${VPN_CIDR} -> ${iface})"
  else
    iptables -t nat -A POSTROUTING -s "${VPN_CIDR}" -o "${iface}" -j MASQUERADE
    log "Added NAT rule (${VPN_CIDR} -> ${iface})"
  fi
}
