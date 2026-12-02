#!/usr/bin/env bash
# Capture rollback artifacts: binary version, config, unit, service state.
# Does not stop services or alter firewall. Gated for host mutation paths.
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: backup.sh [--outdir DIR] [--dry-run]

Creates a timestamped backup bundle of:
  - installed VERSION marker
  - config directory
  - systemd unit file (if present)
  - systemctl is-enabled / is-active snapshot
  - optional firewall inventory (read-only)

In audit phase, only --dry-run is allowed unless SB_AUDIT_PHASE=0.
EOF
}

outdir="${DEFAULT_BACKUP_ROOT}"
dry_run=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --outdir)
      [[ $# -ge 2 ]] || die "--outdir requires a value"
      outdir="$2"
      shift 2
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

load_version_lock
ts="$(date -u +%Y%m%dT%H%M%SZ)"
bundle="${outdir}/sb-min-backup-${ts}"

if [[ "${dry_run}" -eq 1 ]]; then
  info "dry-run backup would write: ${bundle}"
  exit 0
fi

assert_gate_open "backup"
require_cmd mkdir cp tar sha256sum systemctl

mkdir -p -- "${bundle}/meta" "${bundle}/config" "${bundle}/systemd" "${bundle}/firewall"
chmod 700 "${bundle}"

if [[ -f "${DEFAULT_PREFIX}/VERSION" ]]; then
  cp -a -- "${DEFAULT_PREFIX}/VERSION" "${bundle}/meta/VERSION"
fi
if [[ -x "${DEFAULT_PREFIX}/bin/sing-box" ]]; then
  sha256sum -- "${DEFAULT_PREFIX}/bin/sing-box" >"${bundle}/meta/sing-box.sha256" || true
  "${DEFAULT_PREFIX}/bin/sing-box" version >"${bundle}/meta/sing-box.version.txt" 2>&1 || true
fi
if [[ -d "${DEFAULT_CONFIG_DIR}" ]]; then
  cp -a -- "${DEFAULT_CONFIG_DIR}/." "${bundle}/config/"
fi
if [[ -f /etc/systemd/system/sing-box-min.service ]]; then
  cp -a -- /etc/systemd/system/sing-box-min.service "${bundle}/systemd/"
fi

{
  printf 'is-enabled: '
  systemctl is-enabled sing-box-min.service 2>&1 || true
  printf 'is-active: '
  systemctl is-active sing-box-min.service 2>&1 || true
  printf 'is-failed: '
  systemctl is-failed sing-box-min.service 2>&1 || true
} >"${bundle}/meta/service-state.txt"

# Read-only firewall inventory; never apply changes here.
{
  if command -v nft >/dev/null 2>&1; then
    echo '### nft list ruleset'
    nft list ruleset 2>&1 || true
  fi
  if command -v iptables-save >/dev/null 2>&1; then
    echo '### iptables-save'
    iptables-save 2>&1 || true
  fi
  if command -v ufw >/dev/null 2>&1; then
    echo '### ufw status verbose'
    ufw status verbose 2>&1 || true
  fi
} >"${bundle}/firewall/inventory.txt"

printf '%s\n' "${ts}" >"${bundle}/meta/created_at_utc"
tar -C "${outdir}" -czf "${bundle}.tar.gz" "$(basename "${bundle}")"
chmod 600 "${bundle}.tar.gz"
sha256sum -- "${bundle}.tar.gz" >"${bundle}.tar.gz.sha256"
info "backup bundle: ${bundle}.tar.gz"
info "SSH and other services are not modified by backup.sh"
