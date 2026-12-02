#!/usr/bin/env bash
# sb-node.sh — 在你自己的 Linux VPS 上安装并启动一个带认证的 sing-box 节点。
#
# 安全边界（脚本自身）：
# - 只从 GitHub 官方 Releases 下载钉扎版本 v1.14.7，并比对可信 SHA256。
# - 不执行任何远程脚本，不关闭 TLS 校验，不自动更新。
# - 随机生成密钥，不用默认口令；密钥不进 journal。
# - 服务以 sing-box-node 用户运行，不授予 root capability。
# - 不修改 SSH、防火墙、DNS、其他服务。
# - 非交互且未带 --confirm 时拒绝执行，避免被 curl|bash 误跑。
#
# 做不到的事：不能证明 sing-box 或操作系统“永远没有漏洞”。
# 出现官方安全公告时，应停止使用并人工更换钉扎版本，而不是追 latest。
#
# shellcheck shell=bash

set -euo pipefail
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

VERSION="1.14.7"
TAG="v1.14.7"
PREFIX="/opt/sing-box-node"
CONFIG_DIR="/etc/sing-box-node"
STATE_DIR="/var/lib/sing-box-node"
UNIT_NAME="sing-box-node.service"
UNIT_PATH="/etc/systemd/system/${UNIT_NAME}"
CLIENT_NOTE="/root/sing-box-node.txt"
BACKUP_ROOT="/var/backups/sing-box-node"
SERVICE_USER="sing-box-node"
AMD64_SHA256="f75e976ec0159c7d4734708d66247303a3f5c923614aa37c5764bfd82e57b97a"
AMD64_SIZE="32006206"
ARM64_SHA256="281d1ac13395622b14c79db146403fdae6d16b1eb7ac421dfbc29e55a6e0d54a"
ARM64_SIZE="29416390"

PORT="8443"
LISTEN="0.0.0.0"
CONFIRM=0
DRY_RUN=0
FORCE=0
DO_UNINSTALL=0
PURGE=0
DO_STATUS=0
DO_SHOW=0

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

info() {
  printf '%s\n' "$*"
}

usage() {
  cat <<'EOF'
用法（在 VPS 上，用 root）:
  sudo ./sb-node.sh --confirm
  sudo ./sb-node.sh --confirm --port 8443 --listen 0.0.0.0

其他:
  ./sb-node.sh --dry-run          只打印将要做的事
  sudo ./sb-node.sh --status      查看服务是否在跑（不显示密钥）
  sudo ./sb-node.sh --show        显示已写入的连接参数
  sudo ./sb-node.sh --uninstall --confirm
  sudo ./sb-node.sh --uninstall --purge --confirm

说明:
  节点协议是 sing-box 官方 Shadowsocks 2022（仅 TCP + multiplex）。
  密钥在安装时随机生成。
  脚本不放行防火墙、不改 SSH。装好后需要你自己在云安全组放行对应 TCP 端口。
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --confirm) CONFIRM=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --force) FORCE=1; shift ;;
      --uninstall) DO_UNINSTALL=1; shift ;;
      --purge) PURGE=1; shift ;;
      --status) DO_STATUS=1; shift ;;
      --show) DO_SHOW=1; shift ;;
      --port)
        [[ $# -ge 2 ]] || die "--port 需要端口号"
        PORT="$2"
        shift 2
        ;;
      --listen)
        [[ $# -ge 2 ]] || die "--listen 需要地址"
        LISTEN="$2"
        shift 2
        ;;
      -h|--help|help) usage; exit 0 ;;
      *) die "未知参数: $1（用 --help）" ;;
    esac
  done
}

valid_port() {
  local p="$1"
  [[ "${p}" =~ ^[0-9]+$ ]] || return 1
  [[ "${p}" -ge 1024 && "${p}" -le 65535 ]] || return 1
  [[ "${p}" != "22" && "${p}" != "53" ]] || return 1
  return 0
}

valid_listen() {
  local ip="$1" o
  case "${ip}" in
    0.0.0.0|::) return 0 ;;
  esac
  [[ "${ip}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  for o in "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}"; do
    [[ "${o}" -le 255 ]] || return 1
  done
  return 0
}

require_root() {
  [[ "$(id -u)" -eq 0 ]] || die "安装/卸载需要 root：sudo ./sb-node.sh --confirm"
}

require_tools() {
  local c
  for c in curl sha256sum tar python3 systemctl install useradd id stat; do
    command -v "${c}" >/dev/null 2>&1 || die "缺少命令: ${c}"
  done
}

confirm_or_refuse() {
  if [[ "${CONFIRM}" -eq 1 ]]; then
    return 0
  fi
  if [[ -t 0 ]]; then
    info "即将修改本机：安装官方 sing-box ${TAG}，创建用户 ${SERVICE_USER}，监听 ${LISTEN}:${PORT}。"
    info "不会修改 SSH 和防火墙。输入 YES 继续，其他键取消。"
    local answer
    read -r answer
    [[ "${answer}" == "YES" ]] || die "已取消"
    return 0
  fi
  die "非交互环境必须显式传入 --confirm"
}

detect_arch() {
  local m
  m="$(uname -m)"
  case "${m}" in
    x86_64|amd64) printf 'amd64\n' ;;
    aarch64|arm64) printf 'arm64\n' ;;
    *) die "不支持的架构: ${m}（仅 amd64/arm64）" ;;
  esac
}

artifact_url() {
  local arch="$1"
  printf 'https://github.com/SagerNet/sing-box/releases/download/%s/sing-box-%s-linux-%s.tar.gz\n' \
    "${TAG}" "${VERSION}" "${arch}"
}

expected_sha() {
  case "$1" in
    amd64) printf '%s\n' "${AMD64_SHA256}" ;;
    arm64) printf '%s\n' "${ARM64_SHA256}" ;;
    *) die "无摘要: $1" ;;
  esac
}

expected_size() {
  case "$1" in
    amd64) printf '%s\n' "${AMD64_SIZE}" ;;
    arm64) printf '%s\n' "${ARM64_SIZE}" ;;
    *) die "无大小: $1" ;;
  esac
}

download_verified() {
  local arch="$1" dest="$2" url sha size actual
  url="$(artifact_url "${arch}")"
  sha="$(expected_sha "${arch}")"
  size="$(expected_size "${arch}")"
  [[ "${url}" == https://github.com/SagerNet/sing-box/releases/download/v1.14.7/* ]] \
    || die "拒绝非官方下载地址"
  info "下载 ${url}"
  curl -fL --proto '=https' --tlsv1.2 --retry 3 --retry-delay 2 \
    -o "${dest}" -- "${url}"
  actual="$(stat -c '%s' "${dest}")"
  [[ "${actual}" == "${size}" ]] || die "文件大小不符: 期望 ${size} 实际 ${actual}"
  printf '%s  %s\n' "${sha}" "${dest}" | sha256sum -c -
}

assert_archive_safe() {
  local tarfile="$1"
  if tar -tzf "${tarfile}" | grep -Eq '(^/|(^|/)\.\.(/|$))'; then
    die "压缩包内含不安全路径，已中止"
  fi
}

write_config() {
  local password="$1"
  [[ "${password}" =~ ^[A-Za-z0-9+/]{22}==$ ]] || die "密钥格式异常，已中止"
  SB_NODE_PASSWORD="${password}" SB_NODE_PORT="${PORT}" SB_NODE_LISTEN="${LISTEN}" \
    python3 - <<'PY'
import json, os
from pathlib import Path
cfg = {
    "log": {"level": "info", "timestamp": True},
    "inbounds": [{
        "type": "shadowsocks",
        "tag": "ss-in",
        "listen": os.environ["SB_NODE_LISTEN"],
        "listen_port": int(os.environ["SB_NODE_PORT"]),
        "network": "tcp",
        "method": "2022-blake3-aes-128-gcm",
        "password": os.environ["SB_NODE_PASSWORD"],
        "multiplex": {"enabled": True},
    }],
    "outbounds": [{"type": "direct", "tag": "direct"}],
}
path = Path("/etc/sing-box-node/config.json")
path.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
os.chmod(path, 0o640)
PY
  unset SB_NODE_PASSWORD
  chown "root:${SERVICE_USER}" "${CONFIG_DIR}/config.json"
}

install_unit() {
  local bundled
  bundled="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/systemd/sing-box-node.service"
  if [[ -f "${bundled}" ]]; then
    install -m 0644 "${bundled}" "${UNIT_PATH}"
    return 0
  fi
  cat >"${UNIT_PATH}" <<'EOF'
[Unit]
Description=sing-box private node (pinned official binary)
Documentation=https://sing-box.sagernet.org
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=sing-box-node
Group=sing-box-node
WorkingDirectory=/var/lib/sing-box-node
StateDirectory=sing-box-node
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ProtectKernelModules=true
ProtectControlGroups=true
RestrictSUIDSGID=true
RestrictRealtime=true
LockPersonality=true
SystemCallArchitectures=native
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6 AF_NETLINK
CapabilityBoundingSet=
AmbientCapabilities=
ReadWritePaths=/var/lib/sing-box-node
ReadOnlyPaths=/etc/sing-box-node /opt/sing-box-node
ExecStartPre=/opt/sing-box-node/bin/sing-box check -c /etc/sing-box-node/config.json
ExecStart=/opt/sing-box-node/bin/sing-box -D /var/lib/sing-box-node -c /etc/sing-box-node/config.json run
Restart=on-failure
RestartSec=5s
TimeoutStartSec=20s
TimeoutStopSec=20s
LimitNOFILE=1048576
StandardOutput=journal
StandardError=journal
SyslogIdentifier=sing-box-node

[Install]
WantedBy=multi-user.target
EOF
  chmod 0644 "${UNIT_PATH}"
}

write_client_note() {
  local password="$1"
  umask 077
  cat >"${CLIENT_NOTE}" <<EOF
sing-box 节点连接参数（仅 root 可读）
协议: shadowsocks
加密: 2022-blake3-aes-128-gcm
地址: 填这台 VPS 的公网 IP
端口: ${PORT}
密码: ${password}
传输: tcp
multiplex: 开启
版本: ${TAG}
生成时间(UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)

脚本没有修改防火墙，也没有修改 SSH。
请只在云安全组/系统防火墙放行 TCP ${PORT}。不要动 22 端口。
EOF
  chmod 0600 "${CLIENT_NOTE}"
}

backup_existing() {
  local ts dest
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  dest="${BACKUP_ROOT}/${ts}"
  install -d -m 0700 "${BACKUP_ROOT}" "${dest}"
  if [[ -f "${CONFIG_DIR}/config.json" ]]; then
    cp -a "${CONFIG_DIR}/config.json" "${dest}/config.json"
  fi
  if [[ -f "${CLIENT_NOTE}" ]]; then
    cp -a "${CLIENT_NOTE}" "${dest}/sing-box-node.txt"
  fi
  chmod 0700 "${dest}"
  info "已备份旧配置到 ${dest}"
}

cmd_status() {
  if [[ ! -f "${UNIT_PATH}" ]]; then
    info "未安装 ${UNIT_NAME}"
    exit 0
  fi
  systemctl status "${UNIT_NAME}" --no-pager || true
  if [[ -r "${CONFIG_DIR}/config.json" ]]; then
    python3 - <<'PY'
import json
from pathlib import Path
cfg = json.loads(Path("/etc/sing-box-node/config.json").read_text(encoding="utf-8"))
inbound = cfg["inbounds"][0]
print("listen=%s port=%s method=%s" % (inbound.get("listen"), inbound.get("listen_port"), inbound.get("method")))
PY
  fi
}

cmd_show() {
  require_root
  [[ -f "${CLIENT_NOTE}" ]] || die "没有 ${CLIENT_NOTE}。若配置还在，请用 --force 重新生成（会换新密钥）。"
  cat "${CLIENT_NOTE}"
}

cmd_uninstall() {
  require_root
  confirm_or_refuse
  systemctl stop "${UNIT_NAME}" 2>/dev/null || true
  systemctl disable "${UNIT_NAME}" 2>/dev/null || true
  rm -f "${UNIT_PATH}"
  systemctl daemon-reload
  rm -rf "${PREFIX}"
  if [[ "${PURGE}" -eq 1 ]]; then
    rm -rf "${CONFIG_DIR}" "${STATE_DIR}"
    rm -f "${CLIENT_NOTE}"
    if id "${SERVICE_USER}" >/dev/null 2>&1; then
      userdel "${SERVICE_USER}" 2>/dev/null || true
    fi
    info "已卸载并删除配置与密钥文件"
  else
    info "已停止服务并删除程序。配置仍留在 ${CONFIG_DIR}（未删除密钥）。"
  fi
  info "SSH 和防火墙未改动"
}

cmd_dry_run() {
  local arch
  arch="$(detect_arch)"
  cat <<EOF
dry-run（不会下载、不会安装、不会启动）
版本: ${TAG}
架构: ${arch}
下载: $(artifact_url "${arch}")
可信 SHA256: $(expected_sha "${arch}")
安装到: ${PREFIX}/bin/sing-box
用户: ${SERVICE_USER}（nologin）
监听: ${LISTEN}:${PORT}  协议 shadowsocks 2022 / tcp
配置: ${CONFIG_DIR}/config.json  权限 0640 root:${SERVICE_USER}
服务: ${UNIT_NAME}  非 root，无 capability
密钥文件: ${CLIENT_NOTE}  权限 0600
防火墙: 不修改
SSH: 不修改
EOF
}

install_node() {
  local arch tarball bin_rel password nologin
  require_root
  require_tools
  confirm_or_refuse
  valid_port "${PORT}" || die "端口必须是 1024-65535，且不能是 22 或 53"
  valid_listen "${LISTEN}" || die "listen 只接受 0.0.0.0、:: 或 IPv4 地址"
  arch="$(detect_arch)"

  if [[ -f "${CONFIG_DIR}/config.json" && "${FORCE}" -ne 1 ]]; then
    die "已有配置 ${CONFIG_DIR}/config.json。要换新密钥请加 --force（会先备份）。"
  fi
  if [[ -f "${CONFIG_DIR}/config.json" && "${FORCE}" -eq 1 ]]; then
    backup_existing
  fi

  tmp="$(mktemp -d /tmp/sb-node.XXXXXX)"
  chmod 700 "${tmp}"
  # Path is fixed here on purpose: EXIT runs after this function's locals are gone.
  # shellcheck disable=SC2064
  trap "rm -rf -- ${tmp}" EXIT

  tarball="${tmp}/sing-box.tar.gz"
  download_verified "${arch}" "${tarball}"
  assert_archive_safe "${tarball}"
  mkdir -p "${tmp}/extract"
  tar -xzf "${tarball}" -C "${tmp}/extract"
  bin_rel="sing-box-${VERSION}-linux-${arch}/sing-box"
  [[ -f "${tmp}/extract/${bin_rel}" && ! -L "${tmp}/extract/${bin_rel}" ]] \
    || die "压缩包内没有预期的 sing-box 程序"

  if ! id "${SERVICE_USER}" >/dev/null 2>&1; then
    if [[ -x /usr/sbin/nologin ]]; then
      nologin="/usr/sbin/nologin"
    elif [[ -x /sbin/nologin ]]; then
      nologin="/sbin/nologin"
    else
      die "找不到 nologin，拒绝创建可登录用户"
    fi
    useradd --system --user-group --home "${STATE_DIR}" --shell "${nologin}" "${SERVICE_USER}"
  fi
  install -d -m 0755 -o root -g root "${PREFIX}/bin"
  install -d -m 0750 -o root -g "${SERVICE_USER}" "${CONFIG_DIR}"
  install -d -m 0750 -o "${SERVICE_USER}" -g "${SERVICE_USER}" "${STATE_DIR}"
  install -m 0755 -o root -g root "${tmp}/extract/${bin_rel}" "${PREFIX}/bin/sing-box"
  printf '%s\n' "${TAG}" >"${PREFIX}/VERSION"
  chmod 0644 "${PREFIX}/VERSION"

  password="$(python3 -c 'import os,base64; print(base64.b64encode(os.urandom(16)).decode())')"
  write_config "${password}"
  install_unit

  "${PREFIX}/bin/sing-box" check -c "${CONFIG_DIR}/config.json"
  systemctl daemon-reload
  systemctl enable --now "${UNIT_NAME}"
  if ! systemctl is-active --quiet "${UNIT_NAME}"; then
    journalctl -u "${UNIT_NAME}" -n 40 --no-pager || true
    die "服务没有保持运行。防火墙和 SSH 未改动。"
  fi

  write_client_note "${password}"
  unset password
  info ""
  info "安装完成。服务 ${UNIT_NAME} 正在运行。"
  info "连接参数在 ${CLIENT_NOTE}（权限 600，仅 root）。"
  info "本脚本没有修改防火墙，也没有修改 SSH。"
  info "请在云安全组放行 TCP ${PORT}，不要改 22 端口。"
  info ""
  cat "${CLIENT_NOTE}"
}

main() {
  parse_args "$@"
  if [[ "${DO_STATUS}" -eq 1 ]]; then
    cmd_status
    exit 0
  fi
  if [[ "${DO_SHOW}" -eq 1 ]]; then
    cmd_show
    exit 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    valid_port "${PORT}" || die "端口不合法"
    valid_listen "${LISTEN}" || die "listen 不合法"
    cmd_dry_run
    exit 0
  fi
  if [[ "${DO_UNINSTALL}" -eq 1 ]]; then
    cmd_uninstall
    exit 0
  fi
  install_node
}

main "$@"
