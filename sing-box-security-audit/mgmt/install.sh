#!/usr/bin/env bash
# Install pinned sing-box binary + hardened unit. Gated; no-op in audit phase.
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: install.sh [--prefix DIR] [--artifact PATH] [--dry-run]

Installs VERSION.lock-pinned binary layout and systemd unit.
Refuses to run while SB_AUDIT_PHASE=1 (default) or without SB_MIN_CONFIRM.

Does not modify firewall rules. Does not fetch remote update scripts.
EOF
}

prefix="${DEFAULT_PREFIX}"
artifact=""
dry_run=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix)
      [[ $# -ge 2 ]] || die "--prefix requires a value"
      prefix="$2"
      shift 2
      ;;
    --artifact)
      [[ $# -ge 2 ]] || die "--artifact requires a value"
      artifact="$2"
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

if [[ "${dry_run}" -eq 1 ]]; then
  info "dry-run plan:"
  info "  version=${SING_BOX_TAG}"
  info "  prefix=${prefix}"
  info "  config_dir=${DEFAULT_CONFIG_DIR}"
  info "  state_dir=${DEFAULT_STATE_DIR}"
  info "  user=${DEFAULT_USER}"
  info "  unit=${REPO_ROOT}/systemd/sing-box-min.service"
  info "  firewall=not modified by this script"
  exit 0
fi

assert_gate_open "install"

require_cmd install tar sha256sum systemctl id getent useradd

[[ "$(id -u)" -eq 0 ]] || die "install requires root after gate open"

arch="$(detect_arch)"
expected="$(sha256_for_arch "${arch}")"
name="$(artifact_for_arch "${arch}")"

if [[ -z "${artifact}" ]]; then
  artifact="${REPO_ROOT}/artifacts/${name}"
fi
[[ -f "${artifact}" ]] || die "missing artifact: ${artifact} (run download.sh first)"
verify_sha256 "${artifact}" "${expected}"

tmp="$(safe_tmpdir)"
trap 'rm -rf -- "${tmp}"' EXIT
mkdir -p "${tmp}/extract"
tar -xzf "${artifact}" -C "${tmp}/extract"

# Official tarball layout: sing-box-<ver>-linux-<arch>/sing-box
bin_path="$(find "${tmp}/extract" -type f -name sing-box | head -n 1 || true)"
[[ -n "${bin_path}" && -f "${bin_path}" ]] || die "sing-box binary not found in archive"
# Reject unexpected symlink escape
[[ ! -L "${bin_path}" ]] || die "refusing symlinked binary in archive"

if ! getent passwd "${DEFAULT_USER}" >/dev/null; then
  useradd --system --home "${DEFAULT_STATE_DIR}" --shell /usr/sbin/nologin "${DEFAULT_USER}"
fi

install -d -m 0755 "${prefix}/bin" "${DEFAULT_CONFIG_DIR}" "${DEFAULT_STATE_DIR}"
install -m 0755 "${bin_path}" "${prefix}/bin/sing-box"
chown root:root "${prefix}/bin/sing-box"

if [[ ! -f "${DEFAULT_CONFIG_DIR}/config.json" ]]; then
  install -m 0640 -o root -g "${DEFAULT_USER}" \
    "${REPO_ROOT}/config/config.example.json" \
    "${DEFAULT_CONFIG_DIR}/config.json"
fi
chmod 0640 "${DEFAULT_CONFIG_DIR}/config.json"
chown root:"${DEFAULT_USER}" "${DEFAULT_CONFIG_DIR}/config.json"
chown "${DEFAULT_USER}:${DEFAULT_USER}" "${DEFAULT_STATE_DIR}"
chmod 0750 "${DEFAULT_STATE_DIR}"

install -m 0644 "${REPO_ROOT}/systemd/sing-box-min.service" /etc/systemd/system/sing-box-min.service
systemctl daemon-reload

printf '%s\n' "${SING_BOX_TAG}" >"${prefix}/VERSION"
chmod 0644 "${prefix}/VERSION"
info "installed ${SING_BOX_TAG} to ${prefix}/bin/sing-box"
info "unit installed but not started; enable/start is a separate explicit step"
info "firewall unchanged"
