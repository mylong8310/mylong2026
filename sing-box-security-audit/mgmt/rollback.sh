#!/usr/bin/env bash
# Restore from a backup bundle produced by backup.sh.
# Preserves SSH by never touching sshd or default deny-all firewall flips.
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: rollback.sh --bundle PATH [--dry-run]

Restores:
  - binary tree VERSION + binary from re-verified pinned artifact if present in bundle notes
  - config directory
  - systemd unit file
  - previous enable/active intent (best effort)

Does NOT:
  - auto-apply historical firewall dumps
  - restart sshd
  - pull remote update scripts
EOF
}

bundle=""
dry_run=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle)
      [[ $# -ge 2 ]] || die "--bundle requires a value"
      bundle="$2"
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

[[ -n "${bundle}" ]] || die "--bundle is required"
load_version_lock

if [[ "${dry_run}" -eq 1 ]]; then
  info "dry-run rollback from ${bundle}"
  exit 0
fi

assert_gate_open "rollback"
require_cmd tar systemctl install

[[ "$(id -u)" -eq 0 ]] || die "rollback requires root after gate open"
[[ -f "${bundle}" ]] || die "bundle not found: ${bundle}"

tmp="$(safe_tmpdir)"
trap 'rm -rf -- "${tmp}"' EXIT
tar -xzf "${bundle}" -C "${tmp}"
root="$(find "${tmp}" -mindepth 1 -maxdepth 1 -type d | head -n 1 || true)"
[[ -n "${root}" ]] || die "invalid backup bundle layout"

# Stop only sing-box-min; never touch ssh.
if systemctl list-unit-files sing-box-min.service >/dev/null 2>&1; then
  systemctl stop sing-box-min.service 2>/dev/null || true
fi

if [[ -d "${root}/config" ]]; then
  install -d -m 0750 "${DEFAULT_CONFIG_DIR}"
  cp -a -- "${root}/config/." "${DEFAULT_CONFIG_DIR}/"
  chmod 0640 "${DEFAULT_CONFIG_DIR}/config.json" 2>/dev/null || true
fi

if [[ -f "${root}/systemd/sing-box-min.service" ]]; then
  install -m 0644 "${root}/systemd/sing-box-min.service" /etc/systemd/system/sing-box-min.service
  systemctl daemon-reload
fi

info "config/unit restored from ${bundle}"
info "firewall dumps in the bundle are for manual review only; not applied"
info "review ${root}/meta/service-state.txt then explicitly start/enable if desired"
info "SSH service untouched"
