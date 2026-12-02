#!/usr/bin/env bash
# Download pinned official release artifact and verify trusted SHA256.
# Network: HTTPS GET to github.com only. Does not install or start services.
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

usage() {
  cat <<'EOF'
Usage: download.sh [--outdir DIR] [--arch amd64|arm64] [--dry-run]

Downloads the VERSION.lock-pinned official tarball and verifies SHA256
against the trusted digest recorded from GitHub Releases API.

Does not install binaries, modify systemd, or open firewall ports.
EOF
}

outdir="${REPO_ROOT}/artifacts"
arch=""
dry_run=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --outdir)
      [[ $# -ge 2 ]] || die "--outdir requires a value"
      outdir="$2"
      shift 2
      ;;
    --arch)
      [[ $# -ge 2 ]] || die "--arch requires a value"
      arch="$2"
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

require_cmd curl sha256sum uname mkdir
load_version_lock
[[ -n "${SING_BOX_TAG:-}" ]] || die "SING_BOX_TAG missing after load_version_lock"

if [[ -z "${arch}" ]]; then
  arch="$(detect_arch)"
fi
[[ "${arch}" == "amd64" || "${arch}" == "arm64" ]] || die "unsupported --arch ${arch}"

name="$(artifact_for_arch "${arch}")"
url="$(url_for_arch "${arch}")"
expected="$(sha256_for_arch "${arch}")"

info "pinned version: ${SING_BOX_TAG}"
info "artifact: ${name}"
info "url: ${url}"
info "trusted sha256: ${expected}"
info "digest source: GitHub Releases API asset.digest"

if [[ "${dry_run}" -eq 1 ]]; then
  info "dry-run only; no download performed"
  exit 0
fi

# Download is read-only relative to host services; allowed in audit phase for
# offline verification of the official package. Still no install/start.
mkdir -p -- "${outdir}"
chmod 755 "${outdir}"

tmp="$(safe_tmpdir)"
trap 'rm -rf -- "${tmp}"' EXIT

dest_tmp="${tmp}/${name}"
# Restrict URL host implicitly by using the pinned URL from VERSION.lock only.
[[ "${url}" == https://github.com/SagerNet/sing-box/releases/download/* ]] \
  || die "refusing non-official download URL"

curl -fL --proto '=https' --tlsv1.2 \
  --retry 3 --retry-delay 2 \
  -o "${dest_tmp}" \
  -- "${url}"

verify_sha256 "${dest_tmp}" "${expected}"

final="${outdir}/${name}"
mv -f -- "${dest_tmp}" "${final}"
chmod 644 "${final}"
printf '%s  %s\n' "${expected}" "${name}" >"${outdir}/${name}.sha256"
info "saved: ${final}"
info "wrote digest record: ${outdir}/${name}.sha256"
