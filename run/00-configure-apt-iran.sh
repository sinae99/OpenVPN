#!/usr/bin/env bash
# Step 0: point apt at an Iranian Ubuntu mirror and disable blocked foreign repos.
# Run before install on servers inside Iran. Safe to re-run.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
need_root

CODENAME="$(lsb_release -cs 2>/dev/null || true)"
[[ -n "${CODENAME}" ]] || die "Could not detect Ubuntu codename (install lsb-release or set APT_CODENAME in config.env)"

if [[ -n "${APT_CODENAME:-}" ]]; then
  CODENAME="${APT_CODENAME}"
fi

DISABLED_DIR="/etc/apt/sources.list.d.disabled-by-openvpn"
mkdir -p "${DISABLED_DIR}"

BACKUP_DIR="/etc/apt/openvpn-setup-backup-$(date +%Y%m%d%H%M%S)"
if [[ ! -f /etc/apt/.openvpn-iran-mirror-applied ]]; then
  log "Backing up apt config to ${BACKUP_DIR}..."
  mkdir -p "${BACKUP_DIR}"
  cp -a /etc/apt/sources.list "${BACKUP_DIR}/" 2>/dev/null || true
  cp -a /etc/apt/sources.list.d "${BACKUP_DIR}/" 2>/dev/null || true
  touch /etc/apt/.openvpn-iran-mirror-applied
  log "Backup saved. To restore: sudo cp -a ${BACKUP_DIR}/sources.list /etc/apt/ && sudo cp -a ${BACKUP_DIR}/sources.list.d/* /etc/apt/sources.list.d/"
fi

disable_apt_source() {
  local file="$1"
  local base
  base="$(basename "${file}")"
  [[ -f "${file}" ]] || return 0
  if [[ -f "${DISABLED_DIR}/${base}" ]]; then
    return 0
  fi
  log "  disable: ${base}"
  mv "${file}" "${DISABLED_DIR}/${base}"
}

log "Configuring Iranian mirror: ${APT_MIRROR} (${CODENAME})..."

# Ubuntu 24.04+ uses deb822 .sources files — avoid duplicating sources.list
if [[ -f /etc/apt/sources.list.d/ubuntu.sources ]]; then
  cat > /etc/apt/sources.list.d/ubuntu.sources <<EOF
# Configured by open-vpn/run/00-configure-apt-iran.sh
Types: deb
URIs: ${APT_MIRROR}
Suites: ${CODENAME} ${CODENAME}-updates ${CODENAME}-backports ${CODENAME}-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
  # Empty legacy sources.list to prevent duplicate-target warnings
  cat > /etc/apt/sources.list <<'EOF'
# Ubuntu sources are in /etc/apt/sources.list.d/ubuntu.sources
# Configured by open-vpn/run/00-configure-apt-iran.sh
EOF
else
  cat > /etc/apt/sources.list <<EOF
# Configured by open-vpn/run/00-configure-apt-iran.sh
deb ${APT_MIRROR} ${CODENAME} main restricted universe multiverse
deb ${APT_MIRROR} ${CODENAME}-updates main restricted universe multiverse
deb ${APT_MIRROR} ${CODENAME}-security main restricted universe multiverse
deb ${APT_MIRROR} ${CODENAME}-backports main restricted universe multiverse
EOF
fi

log "Disabling third-party apt sources (docker, ansible PPA, launchpad, etc.)..."
shopt -s nullglob
for list_file in /etc/apt/sources.list.d/*.list; do
  disable_apt_source "${list_file}"
done
for sources_file in /etc/apt/sources.list.d/*.sources; do
  [[ "$(basename "${sources_file}")" == "ubuntu.sources" ]] && continue
  disable_apt_source "${sources_file}"
done
shopt -u nullglob

log "Refreshing package index from Iranian mirror..."
apt-get update -o Acquire::Retries=3

log "Apt configured for Iranian mirror."
