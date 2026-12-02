#!/usr/bin/env bash
# Read-only: fetch official release metadata and digests for re-audit.
# Does not update VERSION.lock automatically.
# shellcheck shell=bash

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:-}"
OUT_DIR="${ROOT}/evidence/release-meta"
mkdir -p "${OUT_DIR}"

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing: $1" >&2
    exit 1
  }
}

if [[ -z "${TAG}" ]]; then
  TAG="$(awk -F= '/^SING_BOX_TAG=/{print $2; exit}' "${ROOT}/mgmt/VERSION.lock")"
  [[ -n "${TAG}" ]] || {
    echo "SING_BOX_TAG not found in VERSION.lock" >&2
    exit 1
  }
fi

require_cmd curl
require_cmd python3

url="https://api.github.com/repos/SagerNet/sing-box/releases/tags/${TAG}"
raw="${OUT_DIR}/${TAG}.api.json"
curl -fsSL --proto '=https' --tlsv1.2 "${url}" -o "${raw}"

python3 - "${raw}" "${OUT_DIR}/${TAG}.digests.tsv" <<'PY'
import json,sys
src,dst=sys.argv[1],sys.argv[2]
with open(src,encoding="utf-8") as f:
    data=json.load(f)
rows=[]
for a in data.get("assets",[]):
    name=a["name"]
    digest=a.get("digest") or ""
    if name.startswith("sing-box-") and name.endswith(".tar.gz") and "linux" in name:
        rows.append((name, digest, str(a.get("size")), a.get("browser_download_url","")))
    if name.startswith("sing-box_") and (name.endswith(".deb") or name.endswith(".rpm")):
        rows.append((name, digest, str(a.get("size")), a.get("browser_download_url","")))
with open(dst,"w",encoding="utf-8") as out:
    out.write("name\tdigest\tsize\turl\n")
    for r in rows:
        out.write("\t".join(r)+"\n")
print(f"wrote {dst} ({len(rows)} rows)")
print("tag:", data.get("tag_name"), "prerelease:", data.get("prerelease"), "published:", data.get("published_at"))
PY

echo "NOTE: compare digests to mgmt/VERSION.lock manually; do not auto-promote."
