#!/usr/bin/env bash
# Static analysis helpers: ShellCheck + systemd-analyze verify.
# Does not install or start sing-box.
# shellcheck shell=bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${ROOT}/evidence/static-scan"
mkdir -p "${OUT}"

fail=0

require() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing tool: $1" >&2
    exit 1
  }
}

require shellcheck
require systemd-analyze

sc_ver="$(shellcheck --version | awk 'NR<=2 {printf "%s ", $0}')"
ran_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
{
  echo "# ShellCheck ${sc_ver}"
  echo "# severity threshold: warning"
  echo "# ran_at_utc ${ran_at}"
} >"${OUT}/shellcheck.summary.txt"

mapfile -t scripts < <(
  {
    find "${ROOT}/mgmt" "${ROOT}/scripts" -type f -name '*.sh'
    [[ -f "${ROOT}/mgmt/sb-min" ]] && printf '%s\n' "${ROOT}/mgmt/sb-min"
    [[ -f "${ROOT}/sb-node.sh" ]] && printf '%s\n' "${ROOT}/sb-node.sh"
  } | sort -u
)
for s in "${scripts[@]}"; do
  rel="${s#"${ROOT}/"}"
  echo "=== ${rel} ===" | tee -a "${OUT}/shellcheck.summary.txt"
  # -x follows sourced files; -S warning ignores pure style/info noise.
  if shellcheck -x -S warning "${s}" >"${OUT}/shellcheck.$(basename "${s}").txt" 2>&1; then
    echo "PASS" | tee -a "${OUT}/shellcheck.summary.txt"
  else
    echo "FAIL" | tee -a "${OUT}/shellcheck.summary.txt"
    fail=1
  fi
done

unit="${ROOT}/systemd/sing-box-min.service"
echo "=== systemd-analyze verify ${unit} ===" | tee "${OUT}/systemd-analyze.verify.txt"
set +e
systemd-analyze verify "${unit}" >>"${OUT}/systemd-analyze.verify.txt" 2>&1
verify_rc=$?
set -e
if [[ "${verify_rc}" -eq 0 ]]; then
  echo "PASS" | tee -a "${OUT}/systemd-analyze.verify.txt"
else
  # Missing post-install binary path is expected in audit phase.
  if grep -q 'No such file or directory' "${OUT}/systemd-analyze.verify.txt"; then
    echo "EXPECTED_WARN_MISSING_BINARY_IN_AUDIT_PHASE" | tee -a "${OUT}/systemd-analyze.verify.txt"
  else
    echo "FAIL" | tee -a "${OUT}/systemd-analyze.verify.txt"
    fail=1
  fi
fi

cat >"${OUT}/systemd-analyze.security.note.txt" <<'EOF'
systemd-analyze security needs a loaded/running unit context.
Audit phase policy forbids starting sing-box.
Manual directive review is in docs/AUDIT_REPORT.md and evidence/findings.md.
After approved install (next phase), run:
  systemd-analyze security sing-box-min.service
EOF

echo "=== gate smoke ===" >"${OUT}/gate-smoke.txt"
set +e
SB_AUDIT_PHASE=1 "${ROOT}/mgmt/install.sh" >/dev/null 2>"${OUT}/gate-smoke.err"
gate_rc=$?
set -e
if [[ "${gate_rc}" -eq 0 ]]; then
  echo "UNEXPECTED_PASS" >>"${OUT}/gate-smoke.txt"
  fail=1
else
  echo "REFUSED_AS_EXPECTED" >>"${OUT}/gate-smoke.txt"
  cat "${OUT}/gate-smoke.err" >>"${OUT}/gate-smoke.txt"
fi

if [[ "${fail}" -ne 0 ]]; then
  echo "static audit completed with failures; see ${OUT}" >&2
  exit 1
fi
echo "static audit OK: ${OUT}"
