#!/usr/bin/env bash
# Emit a firewall change plan. Never applies rules unless explicitly forced
# after audit confirmation. Default mode is documentation-only.
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: firewall-plan.sh --port PORT [--proto udp|tcp|both] [--apply]

Without --apply: print impact, authorization requirements, and recovery steps.
With --apply: still refused in audit phase; after gate open, applies a single
ufw allow rule only if ufw is active. nft/iptables are never auto-edited.

Recovery always prefers deleting the specific rule added by this script.
EOF
}

port=""
proto="both"
apply=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port)
      [[ $# -ge 2 ]] || die "--port requires a value"
      port="$2"
      shift 2
      ;;
    --proto)
      [[ $# -ge 2 ]] || die "--proto requires a value"
      proto="$2"
      shift 2
      ;;
    --apply)
      apply=1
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

[[ -n "${port}" ]] || die "--port is required"
[[ "${port}" =~ ^[0-9]+$ && "${port}" -ge 1 && "${port}" -le 65535 ]] || die "invalid port"
[[ "${proto}" == "udp" || "${proto}" == "tcp" || "${proto}" == "both" ]] || die "invalid proto"

cat <<EOF
=== Firewall change plan (sing-box-min) ===
Requested: allow inbound ${proto}/${port} for sing-box-min listener

Impact:
  - Opens ${proto}/${port} on the host to networks permitted by existing policy engine
  - Does not change default INPUT policy
  - Does not touch SSH (22/tcp) rules
  - Does not modify AWS Security Groups, PVE host fw, OpenClash, or DNS

Authorization required:
  - Explicit operator approval of this plan
  - SB_AUDIT_PHASE=0 and ${GATE_ENV_VAR}=${GATE_PHRASE} for --apply
  - Confirm no conflict with existing production allow/deny sets

Recovery:
  - ufw: delete the numbered rule created for ${port}/${proto}
      ufw status numbered
      ufw delete <N>
  - If using cloud SG: revert the SG rule outside this script
  - Backup inventory from backup.sh/firewall/inventory.txt for comparison
  - Validate SSH still works from a second session before disconnecting
EOF

if [[ "${apply}" -eq 1 ]]; then
  echo "Apply mode: requested"
else
  echo "Apply mode: documentation-only"
fi

if [[ "${apply}" -eq 0 ]]; then
  exit 0
fi

assert_gate_open "firewall-apply"
require_cmd ufw
[[ "$(id -u)" -eq 0 ]] || die "firewall apply requires root after gate open"

if ! ufw status | grep -qi 'Status: active'; then
  die "ufw is not active; refusing to invent nft/iptables changes automatically"
fi

case "${proto}" in
  tcp)
    ufw allow "${port}/tcp" comment 'sing-box-min'
    ;;
  udp)
    ufw allow "${port}/udp" comment 'sing-box-min'
    ;;
  both)
    ufw allow "${port}/tcp" comment 'sing-box-min'
    ufw allow "${port}/udp" comment 'sing-box-min'
    ;;
  *)
    die "invalid proto at apply: ${proto}"
    ;;
esac

info "applied ufw allow for ${proto}/${port}; record the rule number for rollback"
info "SSH rules were not modified"
