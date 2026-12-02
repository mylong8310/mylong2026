#!/usr/bin/env bash
# Install and manage the two sing-box node inbounds using the V2.0 audit boundaries.
set +x
set -euo pipefail
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"
export LC_ALL=C
umask 077

readonly VERSION=1.14.7 TAG=v1.14.7
readonly PREFIX=/opt/sing-box-node CONFIG_DIR=/etc/sing-box-node STATE_DIR=/var/lib/sing-box-node
readonly UNIT_NAME=sing-box-node.service SERVICE_USER=sing-box-node
readonly UNIT_PATH=/etc/systemd/system/sing-box-node.service CLIENT_NOTE=/root/sing-box-node.txt
readonly BACKUP_ROOT=/var/backups/sing-box-node
readonly UNIT_SHA=0fd0d2e6608bb6a687287f153ae5e59172691a0480eb9f74921dc83046af5bae
readonly LEGACY_UNIT_SHA=fc781e9f3f30f392b02b75e84bd4a6bc1048fe838d21560026b4443f609ec70c
readonly PREVIOUS_UNIT_SHA=c99244867d12c6fbdb16a97baa892f8394c1abc5731de707b52e4d8340bc0c11
readonly MARKER="${CONFIG_DIR}/.managed" MARKER_CONTENT=sing-box-node-v2

PORT=8443 HY2_PORT='' LISTEN=0.0.0.0 ACTION=install
NODE_ADDRESS=''
REALITY_TARGET='' REALITY_TARGET_PORT=443 REALITY_NAME='' HY2_NAME='' HY2_CERT='' HY2_KEY=''
CONFIRM=0 DRY_RUN=0 FORCE=0 PURGE=0
ARCH='' ASSET='' ASSET_URL='' ASSET_SHA='' ASSET_SIZE=''
TX='' ATOMIC_TMP='' KEEP_BACKUP=0 COMMITTED=0 SYSTEMD_TOUCHED=0 ACCOUNT_CREATED=0
MANAGER_ACTIVE=inactive MANAGER_ENABLED=disabled
SERVICE_UID='' SERVICE_GID='' MANAGED=0
declare -a CHANGED=() CREATED_DIRS=()
declare -A SNAPSHOTS=()

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }

usage() {
  cat <<'EOF'
sudo ./sb-node.sh --confirm --reality-target tls.example.net \
  --reality-server-name tls.example.net --hy2-server-name hy2.example.net \
  --hy2-cert /path/to/fullchain.pem --hy2-key /path/to/privkey.pem

--port 8443               VLESS + REALITY TCP 端口
--hy2-port PORT           Hysteria2 UDP 端口，默认与 --port 相同
--listen 0.0.0.0          IPv4 或 IPv6 监听地址
--node-address IP         节点公网 IP，同时禁止代理访问该地址
--reality-target-port 443 自有 REALITY 握手目标的 TLS 端口
--force                   备份并更换两套节点凭据，或迁移旧版节点
--dry-run                 查看计划，不下载、不写入
--status                  检查 systemd 和监听端口
--show                    显示非敏感连接信息
--uninstall --confirm     停止节点并移除托管程序和 unit，保留配置
--uninstall --purge --confirm
                          同时移除节点当前配置和凭据
EOF
}

parse_args() {
  local positional=0
  while (( $# )); do
    case "$1" in
      --confirm) CONFIRM=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --force) FORCE=1; shift ;;
      --purge) PURGE=1; shift ;;
      --uninstall|--status|--show|--check-permissions)
        [[ "$ACTION" == install ]] || die "只接受一个操作"
        ACTION="${1#--}"; shift ;;
      --port|--hy2-port|--listen|--node-address|--reality-target|--reality-target-port|--reality-server-name|--hy2-server-name|--hy2-cert|--hy2-key)
        [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || die "选项缺少值"
        positional=1
        case "$1" in
          --port) PORT="$2" ;;
          --hy2-port) HY2_PORT="$2" ;;
          --listen) LISTEN="$2" ;;
          --node-address) NODE_ADDRESS="$2" ;;
          --reality-target) REALITY_TARGET="$2" ;;
          --reality-target-port) REALITY_TARGET_PORT="$2" ;;
          --reality-server-name) REALITY_NAME="$2" ;;
          --hy2-server-name) HY2_NAME="$2" ;;
          --hy2-cert) HY2_CERT="$2" ;;
          --hy2-key) HY2_KEY="$2" ;;
        esac
        shift 2 ;;
      -h|--help|help) usage; exit 0 ;;
      *) die "未知选项，请使用 --help" ;;
    esac
  done
  if [[ "$ACTION" != install ]]; then
    (( ! positional && ! FORCE )) || die "此操作不支持安装参数"
    [[ "$ACTION" == uninstall || ( "$PURGE$CONFIRM$DRY_RUN" == 000 ) ]] || die "查询操作不支持变更参数"
  fi
  [[ "$ACTION" == uninstall || "$PURGE" == 0 ]] || die "--purge 仅用于卸载"
  HY2_PORT="${HY2_PORT:-$PORT}"
}

valid_port() {
  [[ "$1" =~ ^[1-9][0-9]{0,4}$ ]] && (( $1 >= $2 && $1 <= 65535 ))
}

validate_inputs() {
  if ! valid_port "$PORT" 1024 || ! valid_port "$HY2_PORT" 1024 || ! valid_port "$REALITY_TARGET_PORT" 1; then
    die "端口不合法，节点必须使用 1024–65535"
  fi
  python3 - "$LISTEN" "$REALITY_TARGET" "$NODE_ADDRESS" "$REALITY_NAME" "$HY2_NAME" <<'PY' || die "监听地址或 TLS 主机名不合法"
import ipaddress
import re
import sys

listen, target, node_address, *names = sys.argv[1:]
def is_ip(value):
    try:
        ipaddress.ip_address(value)
        return "%" not in value
    except ValueError:
        return False

def is_name(value):
    return len(value) <= 253 and "." in value and all(
        re.fullmatch(r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?", label)
        for label in value.split(".")
    ) and not is_ip(value)

sys.exit(not (is_ip(listen) and (not node_address or is_ip(node_address))
              and (not target or is_ip(target) or is_name(target))
              and all(not name or is_name(name) for name in names)))
PY
}

require_tools() {
  local cmd
  for cmd; do
    command -v "$cmd" >/dev/null 2>&1 || die "缺少命令 $cmd"
  done
}

select_asset() {
  case "$(uname -m)" in
    x86_64|amd64)
      ARCH=amd64
      ASSET_SHA=f75e976ec0159c7d4734708d66247303a3f5c923614aa37c5764bfd82e57b97a
      ASSET_SIZE=32006206 ;;
    aarch64|arm64)
      ARCH=arm64
      ASSET_SHA=281d1ac13395622b14c79db146403fdae6d16b1eb7ac421dfbc29e55a6e0d54a
      ASSET_SIZE=29416390 ;;
    *) die "仅支持 Linux amd64 和 arm64" ;;
  esac
  ASSET="sing-box-$VERSION-linux-$ARCH"
  ASSET_URL="https://github.com/SagerNet/sing-box/releases/download/$TAG/$ASSET.tar.gz"
}

file_sha() { sha256sum -- "$1" | cut -d ' ' -f 1; }
exists() { [[ -e "$1" || -L "$1" ]]; }

# Check existing directories before using any descendant. Managed files must not
# be linked elsewhere, including via hard links.
check_dir() {
  local path="$1" owner="$2" mode
  exists "$path" || return 0
  [[ -d "$path" && ! -L "$path" && "$(stat -c '%u' -- "$path")" == "$owner" ]] \
    || die "目录类型或属主不符：$path"
  mode="$(stat -c '%a' -- "$path")"
  (( (8#$mode & 07022) == 0 )) || die "目录权限不符：$path"
}

check_file() {
  local path="$1" mode
  exists "$path" || return 0
  [[ -f "$path" && ! -L "$path" && "$(stat -c '%u:%h' -- "$path")" == 0:1 ]] \
    || die "文件类型、属主或链接数不符：$path"
  mode="$(stat -c '%a' -- "$path")"
  (( (8#$mode & 07022) == 0 )) || die "文件权限不符：$path"
}

read_unit_hash() {
  if exists "$UNIT_PATH"; then file_sha "$UNIT_PATH"; fi
}

inspect_sensitive_permissions() {
  python3 - "$SERVICE_USER" "$CONFIG_DIR" "$CLIENT_NOTE" "$BACKUP_ROOT" "$MARKER" "$PREFIX" <<'PY' \
    || die "敏感路径权限、属组或 ACL 不符合要求"
import errno
import grp
import os
import stat
import sys

user, config_dir, note, backup, marker, prefix = sys.argv[1:]
try:
    group_id = grp.getgrnam(user).gr_gid
except KeyError:
    group_id = None

paths = {
    "/root": (0, 0, 0o700),
    config_dir: (0, group_id, 0o750),
    note: (0, 0, 0o600),
    backup: (0, 0, 0o700),
    marker: (0, 0, 0o600),
}
for name in ("config.json", "hy2.crt", "hy2.key"):
    paths[f"{config_dir}/{name}"] = (0, group_id, 0o640)

# Reject extended access and default ACLs before trusting modes or inherited
# permissions. No ACL utilities or additional packages are needed.
parents = ["/opt", "/etc", "/var", "/var/lib", "/var/backups",
           "/etc/systemd", "/etc/systemd/system", prefix, f"{prefix}/bin"]
try:
    for path in [*parents, *paths]:
        if not os.path.lexists(path):
            continue
        attrs = os.lstat(path)
        if stat.S_ISLNK(attrs.st_mode):
            sys.exit(1)
        if path in paths:
            owner, group, mode = paths[path]
            if (attrs.st_uid, attrs.st_gid, stat.S_IMODE(attrs.st_mode)) != (owner, group, mode):
                print(f"error: sensitive mode or ownership: {path}", file=sys.stderr)
                sys.exit(1)
        for attribute in ("system.posix_acl_access", "system.posix_acl_default"):
            try:
                os.getxattr(path, attribute, follow_symlinks=False)
            except OSError as error:
                if error.errno not in (errno.ENODATA, errno.ENOTSUP):
                    raise
            else:
                print(f"error: extended ACL: {path}", file=sys.stderr)
                sys.exit(1)
except OSError:
    sys.exit(1)
PY
}

inspect_paths() {
  local path installed_hash
  for path in /opt /etc /var /var/lib /var/backups /etc/systemd /etc/systemd/system /root \
    "$PREFIX" "$PREFIX/bin" "$CONFIG_DIR" "$BACKUP_ROOT"; do
    check_dir "$path" 0
  done
  if exists "$BACKUP_ROOT"; then
    [[ "$(stat -c '%a' -- "$BACKUP_ROOT")" == 700 ]] || die "备份目录必须为 0700"
  fi
  for path in "$UNIT_PATH" "$CLIENT_NOTE" "$MARKER" "$CONFIG_DIR/config.json" \
    "$CONFIG_DIR/hy2.crt" "$CONFIG_DIR/hy2.key" "$PREFIX/VERSION" \
    "$PREFIX/bin/sing-box" "$PREFIX/bin/libcronet.so" "$PREFIX/bin/sb-node"; do
    check_file "$path"
  done
  inspect_sensitive_permissions
  installed_hash="$(read_unit_hash)"
  case "$installed_hash" in
    ""|"$UNIT_SHA"|"$PREVIOUS_UNIT_SHA"|"$LEGACY_UNIT_SHA") ;;
    *) die "同名单元不属于当前脚本，拒绝覆盖或卸载" ;;
  esac
  if exists "$MARKER"; then
    [[ "$(stat -c '%u:%g:%a' -- "$MARKER")" == 0:0:600 \
      && "$(< "$MARKER")" == "$MARKER_CONTENT" ]] || die "托管标记无效"
    MANAGED=1
  elif [[ "$installed_hash" == "$LEGACY_UNIT_SHA" || -z "$installed_hash" ]] \
    && [[ -f "$CONFIG_DIR/config.json" && -f "$CLIENT_NOTE" ]] \
    && python3 - "$CONFIG_DIR/config.json" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as file:
        inbounds = json.load(file)["inbounds"]
    rule, = inbounds
    sys.exit(not (rule.get("type") == "shadowsocks" and rule.get("tag") == "ss-in"
                  and rule.get("method") == "2022-blake3-aes-128-gcm"
                  and rule.get("network") == "tcp"))
except (OSError, ValueError, KeyError, TypeError, AttributeError):
    sys.exit(1)
PY
  then
    # The legacy uninstall left the original config and root-only note behind.
    [[ "$(stat -c '%a' -- "$CONFIG_DIR/config.json")" == 640 \
      && "$(stat -c '%u:%g:%a' -- "$CLIENT_NOTE")" == 0:0:600 ]] \
      || die "旧节点文件权限异常"
    MANAGED=1
  else
    for path in "$UNIT_PATH" "$PREFIX" "$CONFIG_DIR" "$STATE_DIR" "$CLIENT_NOTE" "$BACKUP_ROOT"; do
      if exists "$path"; then die "发现没有托管标记的同名路径：$path"; fi
    done
  fi
}

verify_account() {
  local row group shadow login_hash group_shadow group_hash group_admins group_members uid_min gid_min
  row="$(getent passwd "$SERVICE_USER")" || die "缺少本地节点账户"
  group="$(getent group "$SERVICE_USER")" || die "缺少节点专用组"
  # Match the local databases as well as NSS, and check reverse lookups.
  if ! grep -Fxq -- "$row" /etc/passwd || ! grep -Fxq -- "$group" /etc/group; then
    die "拒绝非本地账户或组"
  fi
  local name passwd home shell group_name group_id members
  IFS=: read -r name passwd SERVICE_UID SERVICE_GID _ home shell <<< "$row"
  IFS=: read -r group_name _ group_id members <<< "$group"
  uid_min="$(awk '$1 == "UID_MIN" {n=$2} END {print n ? n : 1000}' /etc/login.defs)"
  gid_min="$(awk '$1 == "GID_MIN" {n=$2} END {print n ? n : 1000}' /etc/login.defs)"
  [[ "$name" == "$SERVICE_USER" && "$group_name" == "$SERVICE_USER" \
    && "$SERVICE_UID" =~ ^[1-9][0-9]*$ && "$SERVICE_GID" =~ ^[1-9][0-9]*$ \
    && "$SERVICE_UID" -lt "$uid_min" && "$SERVICE_GID" -lt "$gid_min" \
    && "$SERVICE_GID" == "$group_id" && -z "$members" \
    && "$home" == "$STATE_DIR" && ( "$shell" == /sbin/nologin || "$shell" == /usr/sbin/nologin ) \
    && -x "$shell" && "$passwd" == x \
    && "$(getent passwd "$SERVICE_UID")" == "$row" \
    && "$(getent group "$SERVICE_GID")" == "$group" \
    && "$(id -G -- "$SERVICE_USER")" == "$SERVICE_GID" ]] \
    || die "节点用户或组属性不符合最小权限要求"
  if ! awk -F: -v uid="$SERVICE_UID" -v gid="$SERVICE_GID" -v name="$SERVICE_USER" \
    '$3 == uid && $1 != name || $4 == gid && $1 != name {bad=1} END {exit bad}' /etc/passwd \
    || ! awk -F: -v gid="$SERVICE_GID" -v name="$SERVICE_USER" \
      '$3 == gid && $1 != name {bad=1} END {exit bad}' /etc/group; then
    die "节点 UID 或 GID 已由其它账户共用"
  fi
  shadow="$(getent shadow "$SERVICE_USER")" || die "无法核验节点账户锁定状态"
  login_hash="${shadow#*:}"
  case "${login_hash%%:*}" in '!'*|'*'*) ;; *) die "节点账户密码未锁定" ;; esac
  group_shadow="$(getent gshadow "$SERVICE_USER")" || die "无法核验节点组锁定状态"
  IFS=: read -r _ group_hash group_admins group_members <<< "$group_shadow"
  [[ -z "$group_admins" && -z "$group_members" ]] || die "节点组存在额外成员或管理员"
  case "$group_hash" in '!'*|'*'*) ;; *) die "节点组密码未锁定" ;; esac
  check_dir "$STATE_DIR" "$SERVICE_UID"
  if exists "$STATE_DIR"; then
    [[ "$(stat -c '%g' -- "$STATE_DIR")" == "$SERVICE_GID" ]] || die "状态目录组不符"
  fi
}

inspect_manager() {
  local row property value fragment='' dropins='' load='' active='' enabled='' rc=0
  row="$(systemctl show "$UNIT_NAME" -p FragmentPath -p DropInPaths -p LoadState \
    -p ActiveState -p UnitFileState 2>/dev/null)" || rc=$?
  while IFS='=' read -r property value; do
    case "$property" in
      FragmentPath) fragment="$value" ;;
      DropInPaths) dropins="$value" ;;
      LoadState) load="$value" ;;
      ActiveState) active="$value" ;;
      UnitFileState) enabled="$value" ;;
    esac
  done <<< "$row"
  [[ -z "$dropins" ]] || die "发现单元覆盖文件，拒绝修改"
  if exists "$UNIT_PATH"; then
    [[ "$rc" == 0 && "$fragment" == "$UNIT_PATH" && "$load" == loaded \
      && ( "$active" == active || "$active" == inactive || "$active" == failed ) \
      && ( "$enabled" == enabled || "$enabled" == disabled ) ]] || die "已安装单元状态不符合预期"
  else
    [[ -z "$fragment" && "$load" == not-found && "$active" == inactive && -z "$enabled" ]] \
      || die "发现其它来源的同名 systemd 单元"
  fi
  MANAGER_ACTIVE="$active"
  MANAGER_ENABLED="${enabled:-disabled}"
}

# Lock the systemd directory inode without creating a lock file or following a
# user-supplied path. All mutations by this entry point share the same lock.
begin_mutation() {
  [[ "$EUID" == 0 ]] || die "此操作需要 root"
  [[ "$CONFIRM" == 1 ]] || die "变更须显式传入 --confirm"
  require_tools awk chown chmod cp cut flock getent grep install mkdir mktemp mv python3 rm rmdir sha256sum stat systemctl
  check_dir /etc/systemd 0
  check_dir /etc/systemd/system 0
  exec 9</etc/systemd/system
  flock -n 9 || die "另一个节点变更正在运行"
  inspect_paths
  inspect_manager
}

create_dir() {
  local mode="$1" owner="$2" group="$3" path="$4"
  if ! exists "$path"; then
    # mkdir uses the already restrictive umask before assigning final access.
    mkdir -- "$path"
    CREATED_DIRS+=("$path")
    chown "$owner:$group" -- "$path"
    chmod "$mode" -- "$path"
  fi
}

start_transaction() {
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP
  create_dir 0755 root root /var/backups
  create_dir 0700 root root "$BACKUP_ROOT"
  TX="$(mktemp -d "$BACKUP_ROOT/revision.XXXXXXXX")"
  mkdir -- "$TX/previous" "$TX/stage"
}

snapshot() {
  local path="$1" copy="$TX/previous/${1//\//_}"
  if exists "$path"; then
    cp -a -- "$path" "$copy"
    SNAPSHOTS["$path"]="$copy"
  else
    SNAPSHOTS["$path"]=""
  fi
}

atomic_copy() {
  local source="$1" path="$2" mode="$3" owner="$4" group="$5"
  ATOMIC_TMP="$(mktemp -- "${path%/*}/.sb-node.XXXXXXXX")" || return 1
  install -m "$mode" -o "$owner" -g "$group" -- "$source" "$ATOMIC_TMP" || return 1
  mv -fT -- "$ATOMIC_TMP" "$path" || return 1
  ATOMIC_TMP=
}

replace_file() {
  CHANGED+=("$2")
  atomic_copy "$@" || die "无法写入节点文件"
}

remove_file() {
  local path="$1"
  if exists "$path"; then
    CHANGED+=("$path")
    rm -- "$path"
  fi
}

rollback() {
  local failed=0 path copy i
  if (( SYSTEMD_TOUCHED )); then
    if exists "$UNIT_PATH"; then systemctl stop "$UNIT_NAME" >/dev/null 2>&1 || failed=1; fi
    if [[ "$MANAGER_ENABLED" == disabled ]] && exists "$UNIT_PATH"; then
      systemctl disable "$UNIT_NAME" >/dev/null 2>&1 || failed=1
    fi
  fi
  for (( i=${#CHANGED[@]}-1; i>=0; i-- )); do
    path="${CHANGED[i]}"
    copy="${SNAPSHOTS[$path]}"
    if [[ -n "$copy" ]]; then
      if ATOMIC_TMP="$(mktemp -- "${path%/*}/.sb-node.XXXXXXXX")" \
        && cp --preserve=all -- "$copy" "$ATOMIC_TMP" \
        && mv -fT -- "$ATOMIC_TMP" "$path"; then
        ATOMIC_TMP=
      else
        failed=1
        if [[ -n "$ATOMIC_TMP" ]]; then rm -f -- "$ATOMIC_TMP" || failed=1; fi
      fi
    else
      rm -f -- "$path" || failed=1
    fi
  done
  if (( SYSTEMD_TOUCHED )); then
    systemctl daemon-reload >/dev/null 2>&1 || failed=1
    if [[ "$MANAGER_ENABLED" == enabled ]]; then
      systemctl enable "$UNIT_NAME" >/dev/null 2>&1 || failed=1
    fi
    if [[ "$MANAGER_ACTIVE" == active ]]; then
      systemctl start "$UNIT_NAME" >/dev/null 2>&1 && service_health quiet || failed=1
    fi
  fi
  if (( ACCOUNT_CREATED )); then userdel -- "$SERVICE_USER" >/dev/null 2>&1 || failed=1; fi
  return "$failed"
}

cleanup() {
  local rc=$? i
  trap - EXIT
  trap '' HUP INT TERM
  set +e
  if [[ -n "$ATOMIC_TMP" ]]; then rm -f -- "$ATOMIC_TMP"; fi
  if (( ! COMMITTED )); then
    if ! rollback; then
      KEEP_BACKUP=1
      printf 'error: 回滚失败。请在 root 下检查恢复快照 %s\n' "$TX" >&2
      rc=1
    elif (( ${#CHANGED[@]} || SYSTEMD_TOUCHED )); then
      info "变更失败，已回滚节点文件和服务状态"
    fi
  fi
  if [[ -n "$TX" ]]; then
    if (( KEEP_BACKUP )); then
      rm -rf -- "$TX/stage" || rc=1
    else
      rm -rf -- "$TX" || rc=1
    fi
  fi
  if (( ! COMMITTED )); then
    for (( i=${#CREATED_DIRS[@]}-1; i>=0; i-- )); do
      rmdir -- "${CREATED_DIRS[i]}" 2>/dev/null || true
    done
  fi
  exit "$rc"
}

download_verified() {
  local bundle="$TX/stage/asset.tar.gz"
  info "下载 $ASSET_URL"
  curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --tlsv1.2 --connect-timeout 15 --max-time 180 --retry 2 -o "$bundle" -- "$ASSET_URL"
  [[ "$(stat -c '%s' -- "$bundle")" == "$ASSET_SIZE" && "$(file_sha "$bundle")" == "$ASSET_SHA" ]] \
    || die "官方发布包大小或 SHA256 不符"
  # Only extract exact regular-file members. Do not apply archive metadata.
  python3 - "$bundle" "$ASSET" "$TX/stage" <<'PY' || die "官方发布包缺少完整的核心及配套库"
import pathlib
import shutil
import sys
import tarfile

archive, prefix, dest = sys.argv[1:]
with tarfile.open(archive, "r:gz") as tar:
    for name in ("sing-box", "libcronet.so"):
        matches = [item for item in tar.getmembers() if item.name == f"{prefix}/{name}"]
        if len(matches) != 1 or not matches[0].isfile() or not matches[0].size:
            sys.exit(1)
        with tar.extractfile(matches[0]) as source, (pathlib.Path(dest) / name).open("xb") as target:
            shutil.copyfileobj(source, target)
PY
  chmod 0755 "$TX/stage/sing-box"
  rm -- "$bundle"
  local version
  version="$("$TX/stage/sing-box" version 2>/dev/null)" || die "官方核心无法运行"
  [[ "${version%%$'\n'*}" == "sing-box version $VERSION" ]] || die "核心版本与发布锁不符"
  info "官方发布包校验通过：$TAG / $ARCH"
}

stage_configuration() {
  local stage="$TX/stage"
  [[ -f "$HY2_CERT" && -f "$HY2_KEY" ]] || die "HY2 需要已签发的 PEM 证书链和私钥"
  install -m 0600 -- "$HY2_CERT" "$stage/hy2.crt"
  install -m 0600 -- "$HY2_KEY" "$stage/hy2.key"
  if ! openssl x509 -in "$stage/hy2.crt" -noout -pubkey >"$stage/cert.pub" 2>/dev/null \
    || ! openssl pkey -in "$stage/hy2.key" -passin pass: -pubout >"$stage/key.pub" 2>/dev/null \
    || ! cmp -s -- "$stage/cert.pub" "$stage/key.pub" \
    || ! openssl verify -partial_chain -trusted "$stage/hy2.crt" -untrusted "$stage/hy2.crt" \
      -verify_hostname "$HY2_NAME" -purpose sslserver "$stage/hy2.crt" >/dev/null 2>&1; then
    die "HY2 证书名称、有效期、用途或私钥不匹配"
  fi
  python3 - "$stage" "$CONFIG_DIR" "$LISTEN" "$PORT" "$HY2_PORT" \
    "$REALITY_TARGET" "$REALITY_TARGET_PORT" "$REALITY_NAME" "$HY2_NAME" "$NODE_ADDRESS" <<'PY' \
    || die "生成双协议配置失败"
import json
import ipaddress
import pathlib
import re
import secrets
import subprocess
import sys
import uuid

stage_name, config_dir, listen, port, hy2_port, target, target_port, reality_name, hy2_name, node_address = sys.argv[1:]
stage = pathlib.Path(stage_name)
addresses = set()
try:
    interfaces = json.loads(subprocess.check_output(["ip", "-json", "address", "show"], text=True))
    for interface in interfaces:
        for address in interface.get("addr_info", []):
            addresses.add(str(ipaddress.ip_address(address["local"])))
    if node_address:
        addresses.add(str(ipaddress.ip_address(node_address)))
except (OSError, ValueError, KeyError, subprocess.SubprocessError):
    sys.exit(1)
try:
    result = subprocess.run([stage / "sing-box", "generate", "reality-keypair"],
                            text=True, capture_output=True, check=True)
    pair = dict(line.split(": ", 1) for line in result.stdout.splitlines())
    private_key, public_key = (pair[key] for key in ("PrivateKey", "PublicKey"))
    if not all(re.fullmatch(r"[A-Za-z0-9_-]{43}", key) for key in (private_key, public_key)):
        sys.exit(1)
except (OSError, subprocess.SubprocessError, KeyError, ValueError):
    sys.exit(1)

user_id, short_id, hy2_password = str(uuid.uuid4()), secrets.token_hex(8), secrets.token_urlsafe(32)
cfg = {
    "log": {"disabled": True},
    "inbounds": [
        {
            "type": "vless", "tag": "vless-reality", "listen": listen, "listen_port": int(port),
            "users": [{"uuid": user_id, "flow": "xtls-rprx-vision"}],
            "tls": {
                "enabled": True, "server_name": reality_name,
                "reality": {
                    "enabled": True, "handshake": {"server": target, "server_port": int(target_port)},
                    "private_key": private_key, "short_id": [short_id],
                },
            },
        },
        {
            "type": "hysteria2", "tag": "hy2", "listen": listen, "listen_port": int(hy2_port),
            "users": [{"name": "node", "password": hy2_password}],
            "tls": {
                "enabled": True, "server_name": hy2_name,
                "certificate_path": f"{config_dir}/hy2.crt", "key_path": f"{config_dir}/hy2.key",
            },
        },
    ],
    "dns": {"servers": [{"type": "local", "tag": "system-dns"}]},
    "route": {
        "default_domain_resolver": "system-dns",
        "rules": [
            {"action": "resolve", "server": "system-dns"},
            {"ip_is_private": True, "action": "reject", "no_drop": True},
            {
                "ip_cidr": [
                    "0.0.0.0/8", "100.64.0.0/10", "224.0.0.0/4", "240.0.0.0/4",
                    "::/96", "::ffff:0:0/96", "64:ff9b::/96", "64:ff9b:1::/48",
                    "100::/64", "2001::/32", "2002::/16", "fc00::/7", "fe80::/10", "ff00::/8",
                    *sorted(addresses),
                ],
                "action": "reject", "no_drop": True,
            },
        ],
    },
    "outbounds": [{"type": "direct", "tag": "direct"}],
}

def write_json(name, content):
    with (stage / name).open("x", encoding="utf-8") as file:
        json.dump(content, file, indent=2)
        file.write("\n")

write_json("config.json", cfg)
tls = cfg["inbounds"][1]["tls"]
tls["certificate_path"], tls["key_path"] = str(stage / "hy2.crt"), str(stage / "hy2.key")
write_json("check.json", cfg)
write_json("client.json", {
    "server": node_address or "填写节点公网地址",
    "vless_reality": {"port": int(port), "server_name": reality_name, "uuid": user_id,
                      "flow": "xtls-rprx-vision", "public_key": public_key, "short_id": short_id},
    "hysteria2": {"port": int(hy2_port), "server_name": hy2_name, "password": hy2_password},
})
PY
  "$stage/sing-box" check -c "$stage/check.json" >/dev/null 2>&1 || die "官方核心拒绝预检配置"
  printf '%s\n' "$MARKER_CONTENT" >"$stage/marker"
  printf '%s\n' "$TAG" >"$stage/VERSION"
}

# Read only safe connection metadata; the same parser drives the health check.
inbound_endpoints() {
  python3 - "$CONFIG_DIR/config.json" <<'PY'
import ipaddress
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as file:
        config = json.load(file)
    labels = {"vless": "tcp", "hysteria2": "udp", "shadowsocks": "tcp"}
    endpoints = []
    for inbound in config["inbounds"]:
        kind = inbound["type"]
        addr = ipaddress.ip_address(inbound["listen"])
        port = inbound["listen_port"]
        if type(port) is not int or not 1024 <= port <= 65535 or "%" in str(addr):
            sys.exit(1)
        endpoints.append((kind, labels[kind], addr, port))
    if [row[0] for row in endpoints] not in (["vless", "hysteria2"], ["shadowsocks"]):
        sys.exit(1)
    for endpoint in endpoints:
        print(*endpoint)
except (OSError, ValueError, KeyError, TypeError, AttributeError):
    sys.exit(1)
PY
}

service_health() {
  local display="${1:-normal}" pid stable=0 last='' endpoints proto addr port sockets endpoint i
  endpoints="$(inbound_endpoints 2>/dev/null)" || return 1
  for (( i=0; i<10; i++ )); do
    pid="$(systemctl show "$UNIT_NAME" -p MainPID --value 2>/dev/null)" || return 1
    if [[ "$pid" =~ ^[1-9][0-9]*$ ]] && systemctl is-active --quiet "$UNIT_NAME"; then
      while read -r _ proto addr port; do
        if [[ "$proto" == tcp ]]; then sockets="$(ss -H -ltnp)" || return 1
        else sockets="$(ss -H -lunp)" || return 1; fi
        if [[ "$addr" == *:* ]]; then endpoint="[$addr]:$port"; else endpoint="$addr:$port"; fi
        if ! awk -v endpoint="$endpoint" -v wildcard="*:$port" -v addr="$addr" -v pid="$pid" \
          '($4 == endpoint || ($4 == wildcard && (addr == "::" || addr == "0.0.0.0"))) &&
           $0 ~ ("pid=" pid ",") {yes=1}
           END {exit !yes}' <<< "$sockets"; then
          pid=
          break
        fi
      done <<< "$endpoints"
    else
      pid=
    fi
    if [[ -n "$pid" && "$pid" == "$last" ]]; then
      stable=$((stable + 1))
      if (( stable == 3 )); then
        [[ "$display" == quiet ]] || info "$UNIT_NAME active，已核对配置中的监听端口"
        return 0
      fi
    else
      stable=0
    fi
    last="$pid"
    sleep 1
  done
  return 1
}

show_metadata() {
  local endpoints
  endpoints="$(inbound_endpoints 2>/dev/null)" || die "没有可读取的节点配置"
  printf '%s\n' "$endpoints"
  if [[ -f "$CLIENT_NOTE" ]]; then info "连接凭据受 root 文件权限保护：$CLIENT_NOTE"; fi
}

cmd_status() {
  [[ "$EUID" == 0 ]] || die "状态检查需要 root 核对监听进程"
  require_tools systemctl ss python3
  [[ -f "$UNIT_PATH" ]] || die "未安装 $UNIT_NAME"
  inspect_paths
  verify_account
  inspect_manager
  show_metadata
  service_health || die "$UNIT_NAME 未通过进程和端口健康检查（systemd: $MANAGER_ACTIVE）"
}

cmd_check_permissions() {
  [[ "$EUID" == 0 ]] || die "权限检查需要 root"
  require_tools python3 stat sha256sum cut getent id awk grep
  inspect_paths
  verify_account
}

install_node() {
  local bundled stage path nologin
  require_tools cmp curl id ip openssl ss useradd userdel
  [[ -n "$REALITY_TARGET" && -n "$REALITY_NAME" && -n "$HY2_NAME" && -n "$HY2_CERT" && -n "$HY2_KEY" ]] \
    || die "须提供自有 REALITY TLS 目标、SNI 和 HY2 域名、证书、私钥"
  bundled="$(dirname -- "${BASH_SOURCE[0]}")/systemd/$UNIT_NAME"
  [[ -f "$bundled" && ! -L "$bundled" && "$(file_sha "$bundled")" == "$UNIT_SHA" ]] \
    || die "配套 systemd 单元缺失或 SHA256 不符，请使用完整审计分支"
  if exists "$CONFIG_DIR/config.json"; then
    (( FORCE )) || die "已有节点配置；换钥或迁移须显式传入 --force"
  fi
  if getent passwd "$SERVICE_USER" >/dev/null; then
    (( MANAGED )) || die "发现未由脚本托管的同名用户"
    verify_account
  elif getent group "$SERVICE_USER" >/dev/null || exists "$STATE_DIR" \
    || exists "$CONFIG_DIR/config.json" || exists "$UNIT_PATH"; then
    die "节点账户或关联路径冲突"
  fi

  start_transaction
  stage="$TX/stage"
  download_verified
  stage_configuration
  install -m 0644 -- "$bundled" "$stage/$UNIT_NAME"
  install -m 0755 -- "${BASH_SOURCE[0]}" "$stage/sb-node"
  [[ "$(file_sha "$stage/$UNIT_NAME")" == "$UNIT_SHA" ]] || die "配套单元在读取时发生变化"
  for path in "$PREFIX/bin/sing-box" "$PREFIX/bin/libcronet.so" "$PREFIX/bin/sb-node" "$PREFIX/VERSION" \
    "$CONFIG_DIR/config.json" "$CONFIG_DIR/hy2.crt" "$CONFIG_DIR/hy2.key" \
    "$UNIT_PATH" "$CLIENT_NOTE" "$MARKER"; do snapshot "$path"; done

  if [[ -z "$SERVICE_UID" ]]; then
    nologin=/usr/sbin/nologin
    if [[ ! -x "$nologin" ]]; then nologin=/sbin/nologin; fi
    [[ -x "$nologin" ]] || die "缺少 nologin"
    useradd --system --user-group --no-create-home --home-dir "$STATE_DIR" \
      --shell "$nologin" -- "$SERVICE_USER" || die "无法创建节点服务账户"
    ACCOUNT_CREATED=1
    verify_account
  fi
  if exists "$UNIT_PATH"; then
    SYSTEMD_TOUCHED=1
    systemctl stop "$UNIT_NAME" >/dev/null 2>&1 || die "无法停止旧节点"
  fi
  create_dir 0755 root root "$PREFIX"
  create_dir 0755 root root "$PREFIX/bin"
  create_dir 0750 root "$SERVICE_GID" "$CONFIG_DIR"
  create_dir 0750 "$SERVICE_UID" "$SERVICE_GID" "$STATE_DIR"
  [[ "$(stat -c '%u:%g:%a' -- "$CONFIG_DIR")" == "0:$SERVICE_GID:750" ]] \
    || die "配置目录属主、属组或权限异常"
  replace_file "$stage/sing-box" "$PREFIX/bin/sing-box" 0755 root root
  replace_file "$stage/sb-node" "$PREFIX/bin/sb-node" 0755 root root
  replace_file "$stage/libcronet.so" "$PREFIX/bin/libcronet.so" 0644 root root
  replace_file "$stage/VERSION" "$PREFIX/VERSION" 0644 root root
  replace_file "$stage/hy2.crt" "$CONFIG_DIR/hy2.crt" 0640 root "$SERVICE_GID"
  replace_file "$stage/hy2.key" "$CONFIG_DIR/hy2.key" 0640 root "$SERVICE_GID"
  replace_file "$stage/config.json" "$CONFIG_DIR/config.json" 0640 root "$SERVICE_GID"
  replace_file "$stage/client.json" "$CLIENT_NOTE" 0600 root root
  replace_file "$stage/marker" "$MARKER" 0600 root root
  replace_file "$stage/$UNIT_NAME" "$UNIT_PATH" 0644 root root
  inspect_sensitive_permissions
  SYSTEMD_TOUCHED=1
  if ! systemctl daemon-reload || ! systemctl enable "$UNIT_NAME" >/dev/null 2>&1 \
    || ! systemctl start "$UNIT_NAME" >/dev/null 2>&1; then
    die "systemd 无法启用或启动节点"
  fi
  service_health || die "节点未通过进程和端口健康检查"
  if [[ -n "${SNAPSHOTS[$CONFIG_DIR/config.json]}" ]]; then
    KEEP_BACKUP=1
    info "上次安装快照：$TX/previous（仅 root）"
  fi
  COMMITTED=1
  info "连接凭据已写入 $CLIENT_NOTE（0600）"
}

cmd_uninstall() {
  local path
  local -a paths=("$UNIT_PATH" "$PREFIX/bin/sing-box" "$PREFIX/bin/libcronet.so" "$PREFIX/bin/sb-node" "$PREFIX/VERSION")
  if (( ! MANAGED )); then info "没有托管的节点"; return 0; fi
  verify_account
  if (( PURGE )); then
    paths+=("$CONFIG_DIR/config.json" "$CONFIG_DIR/hy2.crt" "$CONFIG_DIR/hy2.key" "$CLIENT_NOTE")
  fi
  start_transaction
  for path in "${paths[@]}"; do snapshot "$path"; done
  if exists "$UNIT_PATH"; then
    SYSTEMD_TOUCHED=1
    systemctl stop "$UNIT_NAME" >/dev/null 2>&1 || die "服务停止失败"
    if [[ "$MANAGER_ENABLED" == enabled ]]; then
      systemctl disable "$UNIT_NAME" >/dev/null 2>&1 || die "服务禁用失败"
    fi
    [[ "$(systemctl show "$UNIT_NAME" -p ActiveState --value)" == inactive ]] || die "服务仍未停止"
  fi
  if ! exists "$MARKER"; then
    # Preserve the ownership record across legacy uninstall and later purge.
    printf '%s\n' "$MARKER_CONTENT" >"$TX/stage/marker"
    snapshot "$MARKER"
    replace_file "$TX/stage/marker" "$MARKER" 0600 root root
  fi
  for path in "${paths[@]}"; do remove_file "$path"; done
  if (( SYSTEMD_TOUCHED )); then systemctl daemon-reload || die "无法重新加载 systemd"; fi
  COMMITTED=1
  for path in "$PREFIX/bin" "$PREFIX"; do
    if [[ -d "$path" ]]; then rmdir -- "$path" 2>/dev/null || info "保留非空目录：$path"; fi
  done
  if (( PURGE )); then
    if [[ -d "$STATE_DIR" ]]; then rmdir -- "$STATE_DIR" 2>/dev/null || info "保留非空状态目录：$STATE_DIR"; fi
    info "已移除当前配置和凭据。托管标记、专用账户及历史备份保留。"
  else
    info "已卸载程序和单元，当前配置与凭据保留。"
  fi
}

main() {
  parse_args "$@"
  case "$ACTION" in
    show) cmd_check_permissions; show_metadata; return ;;
    check-permissions) cmd_check_permissions; return ;;
    status) cmd_status; return ;;
    install)
      require_tools python3
      validate_inputs
      select_asset ;;
  esac
  if (( DRY_RUN )); then
    if [[ "$ACTION" == uninstall ]]; then
      info "dry-run：卸载 $UNIT_NAME，purge=$PURGE"
    else
      info "dry-run：$TAG / $ARCH"
      info "$ASSET_URL"
      info "SHA256 $ASSET_SHA"
      info "VLESS + REALITY $LISTEN $PORT/tcp"
      info "Hysteria2 $LISTEN $HY2_PORT/udp"
    fi
    return
  fi
  begin_mutation
  if [[ "$ACTION" == uninstall ]]; then cmd_uninstall; else install_node; fi
}

main "$@"
