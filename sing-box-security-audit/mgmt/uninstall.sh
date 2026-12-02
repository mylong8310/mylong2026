#!/usr/bin/env bash
# Remove minimal management unit artifacts. Gated. Does not alter firewall.
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: uninstall.sh [--purge-config] [--dry-run]

Stops and disables sing-box-min only. Removes unit and optional prefix.
Does not modify firewall, SSH, DNS, OpenClash, PVE, AWS, or MCP.
EOF
}

purge_config=0
dry_run=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --purge-config)
      purge_config=1
      shift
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

if [[ "${dry_run}" -eq 1 ]]; then
  info "dry-run would stop/disable sing-box-min, remove unit and ${DEFAULT_PREFIX}"
  [[ "${purge_config}" -eq 1 ]] && info "dry-run would also remove ${DEFAULT_CONFIG_DIR}"
  exit 0
fi

assert_gate_open "uninstall"
require_cmd systemctl
[[ "$(id -u)" -eq 0 ]] || die "uninstall requires root after gate open"

systemctl stop sing-box-min.service 2>/dev/null || true
systemctl disable sing-box-min.service 2>/dev/null || true
rm -f /etc/systemd/system/sing-box-min.service
systemctl daemon-reload
rm -rf -- "${DEFAULT_PREFIX}"
if [[ "${purge_config}" -eq 1 ]]; then
  rm -rf -- "${DEFAULT_CONFIG_DIR}" "${DEFAULT_STATE_DIR}"
fi
info "uninstall complete; firewall unchanged; SSH untouched"
