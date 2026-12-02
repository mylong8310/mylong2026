#!/usr/bin/env bash
# Shared helpers for the minimal sing-box management unit.
# shellcheck shell=bash

set -euo pipefail

MGMT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${MGMT_ROOT}/.." && pwd)"
VERSION_LOCK="${MGMT_ROOT}/VERSION.lock"
# Defaults are consumed by sibling scripts after sourcing this library.
DEFAULT_PREFIX="/opt/sing-box-min"
DEFAULT_CONFIG_DIR="/etc/sing-box-min"
DEFAULT_STATE_DIR="/var/lib/sing-box-min"
DEFAULT_BACKUP_ROOT="/var/backups/sing-box-min"
DEFAULT_USER="sing-box-min"
GATE_ENV_VAR="SB_MIN_CONFIRM"
GATE_PHRASE="USER_CONFIRMED_NEXT_PHASE"
export MGMT_ROOT REPO_ROOT VERSION_LOCK \
  DEFAULT_PREFIX DEFAULT_CONFIG_DIR DEFAULT_STATE_DIR DEFAULT_BACKUP_ROOT DEFAULT_USER \
  GATE_ENV_VAR GATE_PHRASE

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

info() {
  printf 'info: %s\n' "$*"
}

require_cmd() {
  local c
  for c in "$@"; do
    command -v "${c}" >/dev/null 2>&1 || die "missing required command: ${c}"
  done
}

load_version_lock() {
  [[ -f "${VERSION_LOCK}" ]] || die "VERSION.lock not found: ${VERSION_LOCK}"
  # shellcheck disable=SC1090
  set -a
  # Only accept KEY=VALUE lines without command substitution.
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -z "${line}" || "${line}" =~ ^[[:space:]]*# ]] && continue
    [[ "${line}" =~ ^[A-Z0-9_]+=.+$ ]] || die "invalid VERSION.lock line: ${line}"
    # shellcheck disable=SC2163
    export "${line?}"
  done <"${VERSION_LOCK}"
  set +a
  [[ -n "${SING_BOX_VERSION:-}" ]] || die "SING_BOX_VERSION missing in VERSION.lock"
}

assert_gate_open() {
  local action="$1"
  if [[ "${SB_AUDIT_PHASE:-1}" == "1" ]]; then
    die "audit phase gate: refusing '${action}'. Set SB_AUDIT_PHASE=0 only after user confirmation of audit materials."
  fi
  if [[ "${!GATE_ENV_VAR:-}" != "${GATE_PHRASE}" ]]; then
    die "confirmation gate closed for '${action}'. Export ${GATE_ENV_VAR}=${GATE_PHRASE} after explicit user approval."
  fi
}

detect_arch() {
  local m
  m="$(uname -m)"
  case "${m}" in
    x86_64 | amd64) printf 'amd64\n' ;;
    aarch64 | arm64) printf 'arm64\n' ;;
    *) die "unsupported architecture: ${m}" ;;
  esac
}

artifact_for_arch() {
  local arch="$1"
  # Values are exported by load_version_lock from VERSION.lock.
  case "${arch}" in
    amd64)
      [[ -n "${ARTIFACT_LINUX_AMD64:-}" ]] || die "ARTIFACT_LINUX_AMD64 unset; call load_version_lock"
      printf '%s\n' "${ARTIFACT_LINUX_AMD64}"
      ;;
    arm64)
      [[ -n "${ARTIFACT_LINUX_ARM64:-}" ]] || die "ARTIFACT_LINUX_ARM64 unset; call load_version_lock"
      printf '%s\n' "${ARTIFACT_LINUX_ARM64}"
      ;;
    *)
      die "no pinned artifact for arch: ${arch}"
      ;;
  esac
}

sha256_for_arch() {
  local arch="$1"
  case "${arch}" in
    amd64)
      [[ -n "${ARTIFACT_LINUX_AMD64_SHA256:-}" ]] || die "ARTIFACT_LINUX_AMD64_SHA256 unset"
      printf '%s\n' "${ARTIFACT_LINUX_AMD64_SHA256}"
      ;;
    arm64)
      [[ -n "${ARTIFACT_LINUX_ARM64_SHA256:-}" ]] || die "ARTIFACT_LINUX_ARM64_SHA256 unset"
      printf '%s\n' "${ARTIFACT_LINUX_ARM64_SHA256}"
      ;;
    *) die "no pinned sha256 for arch: ${arch}" ;;
  esac
}

url_for_arch() {
  local arch="$1"
  case "${arch}" in
    amd64)
      [[ -n "${ARTIFACT_LINUX_AMD64_URL:-}" ]] || die "ARTIFACT_LINUX_AMD64_URL unset"
      printf '%s\n' "${ARTIFACT_LINUX_AMD64_URL}"
      ;;
    arm64)
      [[ -n "${ARTIFACT_LINUX_ARM64_URL:-}" ]] || die "ARTIFACT_LINUX_ARM64_URL unset"
      printf '%s\n' "${ARTIFACT_LINUX_ARM64_URL}"
      ;;
    *) die "no pinned url for arch: ${arch}" ;;
  esac
}

verify_sha256() {
  local file="$1"
  local expected="$2"
  local actual
  [[ -f "${file}" ]] || die "file not found for hash check: ${file}"
  [[ "${expected}" =~ ^[a-fA-F0-9]{64}$ ]] || die "trusted sha256 must be 64 hex chars"
  actual="$(sha256sum -- "${file}" | awk '{print $1}')"
  if [[ "${actual}" != "${expected}" ]]; then
    die "SHA256 mismatch for ${file}: expected=${expected} actual=${actual}"
  fi
  info "SHA256 OK: ${file}"
}

safe_tmpdir() {
  local d
  d="$(mktemp -d "${TMPDIR:-/tmp}/sb-min.XXXXXX")"
  chmod 700 "${d}"
  printf '%s\n' "${d}"
}

is_safe_relpath() {
  local p="$1"
  [[ -n "${p}" ]] || return 1
  [[ "${p}" != /* ]] || return 1
  [[ "${p}" != *..* ]] || return 1
  return 0
}
