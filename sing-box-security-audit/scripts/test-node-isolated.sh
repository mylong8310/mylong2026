#!/usr/bin/env bash
# Root integration tests. Run only on a fresh GitHub-hosted VM.
set +x
set -euo pipefail
umask 077

[[ "$EUID" == 0 && "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted \
  && -d "${RUNNER_TEMP:-}" \
  && "$(ps -p 1 -o comm=)" == systemd ]] || { echo "需要临时 GitHub 托管 systemd VM" >&2; exit 1; }

unit=sing-box-node.service
core=/opt/sing-box-node/bin/sing-box
base=/etc/sing-box-node
config="$base/config.json"
note=/root/sing-box-node.txt
unitfile="/etc/systemd/system/$unit"
backups=/var/backups/sing-box-node
for target in "$base" /var/lib/sing-box-node "$note" /opt/sing-box-node "$unitfile" "$backups"; do
  [[ ! -e "$target" && ! -L "$target" ]]
done
if getent passwd sing-box-node >/dev/null || getent group sing-box-node >/dev/null; then
  echo "测试用户或组已经存在，停止测试" >&2
  exit 1
fi

tmp="$(mktemp -d)"
declare -a children=()
step=init
opt_mode="$(stat -c '%a' /opt)"
fixture_ns=sb-node-fixture
cleanup() {
  local pid rc=$?
  for pid in "${children[@]}"; do kill "$pid" 2>/dev/null || true; done
  ip netns del "$fixture_ns" 2>/dev/null || true
  ip link del sb-node-host 2>/dev/null || true
  if [[ -f "$tmp/hosts.before" ]]; then cat "$tmp/hosts.before" >/etc/hosts; fi
  if [[ "$(stat -c '%a' /opt)" != "$opt_mode" ]]; then chmod "$opt_mode" /opt; fi
  if (( rc )); then
    printf 'FAIL %s (exit %s)\n' "$step" "$rc" >&2
    systemctl show "$unit" -p LoadState -p ActiveState -p FragmentPath -p DropInPaths \
      -p UnitFileState -p Result -p ExecMainStatus --no-pager || true
    if [[ -f "$tmp/last-node-output" ]]; then
      # Report matching diagnostic labels only, never raw process output.
      grep -oE '^error: (敏感路径权限、属组或 ACL 不符合要求|目录类型或属主不符|目录权限不符|文件权限不符|同名单元不属于当前脚本|已安装单元状态不符合预期|发现其它来源的同名 systemd 单元|发现单元覆盖文件|配套 systemd 单元缺失|发现没有托管标记|发现未由脚本托管的同名用户|节点用户或组属性不符合|节点 UID 或 GID 已由其它账户共用|无法核验节点组锁定状态|节点组密码未锁定|核心版本与发布锁不符|官方发布包大小或 SHA256 不符|生成双协议配置失败|官方核心拒绝预检配置|HY2 证书名称|systemd 无法启用或启动节点|节点未通过进程和端口健康检查|旧节点文件权限异常|没有可读取的节点配置|已有节点配置|回滚失败)' \
        "$tmp/last-node-output" | sort -u || true
    fi
    if [[ "$step" == legacy* ]]; then
      stat -c '%n %a %u:%g' /opt /opt/sing-box-node /opt/sing-box-node/bin /etc/sing-box-node \
        /var/lib/sing-box-node /var/backups/sing-box-node "$config" "$note" "$unitfile" || true
    fi
  fi
  rm -rf -- "$tmp"
}
trap cleanup EXIT

pass() { printf 'PASS %s\n' "$step"; }

node() {
  local rc=0
  bash ./sb-node.sh "$@" >"$tmp/last-node-output" 2>&1 || rc=$?
  cat "$tmp/last-node-output" >>"$tmp/node-output"
  return "$rc"
}

reject() {
  if "$@"; then printf 'unexpected success in %s\n' "$step" >&2; exit 1; fi
}

printf 'runner arch=%s kernel=%s\n' "$(uname -m)" "$(uname -r)"
systemd --version | head -n 1
openssl version
stat -c 'fixture parent %n mode=%a uid=%u' /opt /etc /var /var/lib /var/backups /etc/systemd /etc/systemd/system /root

step="dry-run and argument guards"
bash ./sb-node.sh --dry-run >"$tmp/dry-a"
bash ./sb-node.sh --dry-run >"$tmp/dry-b"
cmp -s "$tmp/dry-a" "$tmp/dry-b"
grep -q '8443/tcp' "$tmp/dry-a"
grep -q '8443/udp' "$tmp/dry-a"
reject node --dry-run --port 08000
reject node --dry-run --hy2-port 65536
reject node --dry-run --listen 256.0.0.1
reject node --status --uninstall
reject node
reject node --status
[[ ! -e "$unitfile" && ! -e "$backups" ]]
pass

step="fixture TLS, HTTP and UDP on loopback"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$tmp/fixture.key" -out "$tmp/fixture.crt" -days 1 \
  -subj /CN=hy2.test -addext 'subjectAltName=DNS:hy2.test,DNS:tls.test' \
  >/dev/null 2>&1
openssl s_server -accept 127.0.0.1:19443 -tls1_3 -groups X25519 -alpn h2 \
  -cert "$tmp/fixture.crt" -key "$tmp/fixture.key" -www >"$tmp/tls-log" 2>&1 &
children+=("$!")
mkdir "$tmp/http"
printf 'sing-box-loopback-ok\n' >"$tmp/http/index.html"
python3 -m http.server 19444 --bind 127.0.0.1 --directory "$tmp/http" >"$tmp/http-log" 2>&1 &
children+=("$!")
python3 - "$tmp/udp-ready" <<'PY' >"$tmp/udp-log" 2>&1 &
import pathlib
import socket
import sys

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("127.0.0.1", 19445))
pathlib.Path(sys.argv[1]).touch()
while True:
    data, address = sock.recvfrom(1024)
    sock.sendto(data, address)
PY
children+=("$!")
for (( attempt=0; attempt<40; attempt++ )); do
  [[ -f "$tmp/udp-ready" ]] && curl -fsS http://127.0.0.1:19444/ >/dev/null 2>&1 \
    && ss -H -ltn 'sport = :19443' | grep -q '127.0.0.1:19443' && break
  sleep .1
done
[[ -f "$tmp/udp-ready" ]] && curl -fsS http://127.0.0.1:19444/ >/dev/null
pass

step="public-address fixture in an isolated network namespace"
# The global-looking destinations exist only inside this disposable VM's
# namespace. Production routing policy is used without a test allowlist.
ip netns add "$fixture_ns"
ip link add sb-node-host type veth peer name sb-node-peer
ip link set sb-node-peer netns "$fixture_ns"
ip addr add 192.0.2.1/30 dev sb-node-host
ip link set sb-node-host up
ip -n "$fixture_ns" addr add 192.0.2.2/30 dev sb-node-peer
ip -n "$fixture_ns" link set sb-node-peer up
ip -n "$fixture_ns" link set lo up
for address in 93.184.216.34 93.184.216.35 10.77.0.2 169.254.77.2; do
  ip -n "$fixture_ns" addr add "$address/32" dev lo
  ip route add "$address/32" via 192.0.2.2
done
ip -n "$fixture_ns" route add default via 192.0.2.1
cp /etc/hosts "$tmp/hosts.before"
printf '\n93.184.216.34 node-public.test node-mixed.test\n127.0.0.1 node-loop.test node-mixed.test\n10.77.0.2 node-private.test\n169.254.77.2 node-linklocal.test\n' >>/etc/hosts
ip netns exec "$fixture_ns" python3 -m http.server 19444 --bind 0.0.0.0 --directory "$tmp/http" >"$tmp/public-http-log" 2>&1 &
children+=("$!")
ip netns exec "$fixture_ns" python3 - <<'PY' >"$tmp/public-udp-log" 2>&1 &
import selectors
import socket

selector = selectors.DefaultSelector()
for address in ("93.184.216.34", "93.184.216.35", "10.77.0.2", "169.254.77.2"):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind((address, 19445))
    selector.register(sock, selectors.EVENT_READ)
while True:
    for event, _ in selector.select():
        data, address = event.fileobj.recvfrom(1024)
        event.fileobj.sendto(data, address)
PY
children+=("$!")
for (( attempt=0; attempt<40; attempt++ )); do
  if curl --noproxy '*' -fsS http://93.184.216.34:19444/ >/dev/null 2>&1; then break; fi
  sleep .1
done
curl --noproxy '*' -fsS http://10.77.0.2:19444/ >/dev/null
curl --noproxy '*' -fsS http://169.254.77.2:19444/ >/dev/null
curl --noproxy '*' -fsS http://93.184.216.35:19444/ >/dev/null
pass

args=(--confirm --listen 127.0.0.1 --port 18443 --node-address 93.184.216.35 --reality-target 127.0.0.1
  --reality-target-port 19443 --reality-server-name tls.test --hy2-server-name hy2.test
  --hy2-cert "$tmp/fixture.crt" --hy2-key "$tmp/fixture.key")

step="insecure parent blocks installation"
if (( 8#$opt_mode & 0022 )); then
  reject node "${args[@]}"
  grep -q '^error: 目录权限不符：/opt$' "$tmp/node-output"
  # GitHub's image gives /opt mode 0777. Tighten this fixture VM only.
  chmod go-w /opt
fi
[[ ! -e "$backups" && ! -e "$unitfile" ]]
pass

step="missing or modified bundled unit fails before mutation"
mkdir "$tmp/unit-test" "$tmp/unit-test/systemd"
cp sb-node.sh "$tmp/unit-test/"
reject bash "$tmp/unit-test/sb-node.sh" "${args[@]}" >>"$tmp/node-output" 2>&1
if ! grep -q '配套 systemd 单元' "$tmp/node-output"; then
  # No credentials have been generated at this checkpoint.
  cat "$tmp/node-output"
  exit 1
fi
grep -q '配套 systemd 单元' "$tmp/node-output"
printf 'tampered\n' >"$tmp/unit-test/systemd/$unit"
reject bash "$tmp/unit-test/sb-node.sh" "${args[@]}" >>"$tmp/node-output" 2>&1
[[ ! -e "$backups" && ! -e "$unitfile" ]]
pass

step="service user collision fails before mutation"
useradd --no-create-home --shell /bin/bash sing-box-node
reject node "${args[@]}"
grep -q '未由脚本托管的同名用户' "$tmp/node-output"
[[ "$(getent passwd sing-box-node | cut -d: -f7)" == /bin/bash && ! -e "$backups" ]]
userdel sing-box-node
pass

step="failed initial start removes only resources created during the transaction"
reject node "${args[@]}" --hy2-port 19445
grep -q '已回滚节点文件和服务状态' "$tmp/node-output"
[[ ! -e "$unitfile" && ! -e "$base" && ! -e "$note" && ! -e "$backups" && ! -e /opt/sing-box-node ]]
[[ ! -e /var/lib/sing-box-node ]]
if getent passwd sing-box-node >/dev/null || getent group sing-box-node >/dev/null; then exit 1; fi
pass

step="official archive and real systemd install"
node "${args[@]}"
systemctl is-enabled --quiet "$unit"
systemctl is-active --quiet "$unit"
[[ "$(stat -c '%u:%a' "$note")" == 0:600 ]]
[[ "$(stat -c '%u:%a' "$config")" == 0:640 ]]
[[ "$(stat -c '%u:%a' "$base/hy2.key")" == 0:640 ]]
[[ "$(stat -c '%u:%a' /opt/sing-box-node/bin/libcronet.so)" == 0:644 ]]
"$core" version
install -m 0644 "$core" "$RUNNER_TEMP/verified-sing-box"
systemd-analyze verify "$unitfile"
systemd-analyze security --offline=yes "$unitfile"
node --show
node --status
pass

step="VLESS REALITY and Hysteria2 authenticated traffic with production egress policy"
python3 - "$note" "$tmp" <<'PY'
import json
import pathlib
import sys
import uuid

note, tmp = map(pathlib.Path, sys.argv[1:])
details = json.loads(note.read_text())
reality, hy2 = details["vless_reality"], details["hysteria2"]
config = {
    "log": {"disabled": True},
    "inbounds": [
        {"type": "socks", "tag": "reality-test", "listen": "127.0.0.1", "listen_port": 19481},
        {"type": "socks", "tag": "hy2-test", "listen": "127.0.0.1", "listen_port": 19482},
    ],
    "outbounds": [
        {"type": "vless", "tag": "reality-test", "server": "127.0.0.1",
         "server_port": reality["port"], "uuid": reality["uuid"], "flow": reality["flow"],
         "tls": {"enabled": True, "server_name": reality["server_name"],
                 "utls": {"enabled": True, "fingerprint": "chrome"},
                 "reality": {"enabled": True, "public_key": reality["public_key"],
                             "short_id": reality["short_id"]}}},
        {"type": "hysteria2", "tag": "hy2-test", "server": "127.0.0.1",
         "server_port": hy2["port"], "password": hy2["password"],
         "tls": {"enabled": True, "server_name": hy2["server_name"],
                 "certificate_path": str(tmp / "fixture.crt")}},
    ],
    "route": {"rules": [
        {"inbound": ["reality-test"], "action": "route", "outbound": "reality-test"},
        {"inbound": ["hy2-test"], "action": "route", "outbound": "hy2-test"},
    ]},
}
for tag, port, field in (("reality-test", 19483, "uuid"), ("hy2-test", 19484, "password")):
    source = next(item for item in config["outbounds"] if item["tag"] == tag)
    invalid_tag = tag + "-invalid"
    config["outbounds"].append({**source, "tag": invalid_tag, field: str(uuid.uuid4())})
    config["inbounds"].append({"type": "socks", "tag": invalid_tag, "listen": "127.0.0.1",
                               "listen_port": port})
    config["route"]["rules"].append({"inbound": [invalid_tag], "action": "route",
                                    "outbound": invalid_tag})
(tmp / "client.json").write_text(json.dumps(config))
PY
"$core" check -c "$tmp/client.json" >"$tmp/client-check" 2>&1
"$core" run -c "$tmp/client.json" >"$tmp/client-log" 2>&1 &
children+=("$!")
for client_port in 19481 19482; do
  for (( attempt=0; attempt<20; attempt++ )); do
    if result="$(curl -fsS --noproxy '' --max-time 3 --socks5-hostname "127.0.0.1:$client_port" \
      http://93.184.216.34:19444/ 2>/dev/null)"; then break; fi
    sleep .25
  done
  [[ "$result" == sing-box-loopback-ok ]]
  unset result
done
for client_port in 19483 19484; do
  ss -H -ltn "sport = :$client_port" | grep -q "127.0.0.1:$client_port"
  reject curl -fsS --noproxy '' --max-time 3 --socks5-hostname "127.0.0.1:$client_port" \
    http://93.184.216.34:19444/ >"$tmp/rejected-client" 2>&1
done
python3 - <<'PY'
import socket
import struct

with socket.create_connection(("127.0.0.1", 19482), timeout=5) as control, \
        control.makefile("rb") as stream, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
    control.sendall(b"\x05\x01\x00")
    assert stream.read(2) == b"\x05\x00"
    control.sendall(b"\x05\x03\x00\x01" + b"\x00" * 6)
    assert stream.read(4) == b"\x05\x00\x00\x01"
    host = socket.inet_ntoa(stream.read(4))
    port, = struct.unpack("!H", stream.read(2))
    address = b"\x00\x00\x00\x01" + socket.inet_aton("93.184.216.34") + struct.pack("!H", 19445)
    udp.settimeout(8)
    udp.sendto(address + b"udp-round-trip", (host, port))
    assert udp.recvfrom(1024)[0] == address + b"udp-round-trip"
PY
pass

step="egress rejects private, link-local, metadata, mapped IPv6 and node addresses"
python3 scripts/test-node-egress.py
pass

step="permissions and ACL drift block status and systemd start"
for path in "$config" "$base/hy2.key" "$base/hy2.crt" "$note" "$base" /root; do
  old_mode="$(stat -c '%a' "$path")"
  chmod o+r "$path"
  if [[ -d "$path" ]]; then chmod o+x "$path"; fi
  reject node --status
  systemctl stop "$unit"
  reject systemctl start "$unit" >/dev/null 2>&1
  chmod "$old_mode" "$path"
  systemctl reset-failed "$unit"
  systemctl start "$unit"
  node --status
done
python3 - "$base/hy2.key" "$tmp/acl.before" <<'PY'
import os
import struct
import sys

path, backup = sys.argv[1:]
with open(backup, "w") as file:
    file.write(str(os.stat(path).st_mode & 0o777))
entries = [(1, 6, 0xffffffff), (2, 4, 65534), (4, 4, 0xffffffff),
           (16, 4, 0xffffffff), (32, 0, 0xffffffff)]
os.setxattr(path, "system.posix_acl_access",
            struct.pack("<I", 2) + b"".join(struct.pack("<HHI", *entry) for entry in entries))
PY
[[ "$(stat -c '%a' "$base/hy2.key")" == 640 ]]
reject node --status
systemctl stop "$unit"
reject systemctl start "$unit" >/dev/null 2>&1
python3 - "$base/hy2.key" <<'PY'
import os
import sys

os.removexattr(sys.argv[1], "system.posix_acl_access")
PY
chmod 0640 "$base/hy2.key"
systemctl reset-failed "$unit"
systemctl start "$unit"
node --status
pass

step="repeat install and certificate mismatch leave running config intact"
old_files=("$config" "$note" "$unitfile" "$core" "$base/hy2.key")
sha256sum "${old_files[@]}" >"$tmp/previous-sums"
reject node "${args[@]}"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 -out "$tmp/other.key"
reject node "${args[@]}" --force --hy2-key "$tmp/other.key"
grep -q 'HY2 证书名称' "$tmp/node-output"
sha256sum --status -c "$tmp/previous-sums"
systemctl is-active --quiet "$unit"
pass

step="occupied UDP port rolls back all previous files and restarts the previous service"
reject node "${args[@]}" --force --hy2-port 19445
grep -q '已回滚节点文件和服务状态' "$tmp/node-output"
sha256sum --status -c "$tmp/previous-sums"
systemctl is-active --quiet "$unit"
systemctl is-enabled --quiet "$unit"
node --status
pass

step="status returns failure for stopped service; console and journal contain no credentials"
systemctl stop "$unit"
reject node --status
systemctl start "$unit"
node --status
journalctl -u "$unit" --no-pager -o cat >"$tmp/journal"
python3 - "$config" "$note" "$tmp/node-output" "$tmp/journal" <<'PY'
import json
import pathlib
import sys

config, note, output, journal = map(pathlib.Path, sys.argv[1:])
data = json.loads(config.read_text())["inbounds"]
vless, hy2 = data
public = json.loads(note.read_text())["vless_reality"]
secrets = [vless["users"][0]["uuid"], vless["tls"]["reality"]["private_key"],
           vless["tls"]["reality"]["short_id"][0], hy2["users"][0]["password"], public["public_key"]]
text = output.read_text() + journal.read_text()
if any(value in text for value in secrets) or "PRIVATE KEY-----" in text:
    sys.exit(1)
PY
pass

step="successful force rotates both credentials and retains the private snapshot"
node "${args[@]}" --force --listen ::1
[[ "$(stat -c '%a' "$backups")" == 700 ]]
python3 - "$note" "$backups" <<'PY'
import json
import pathlib
import sys

note, backups = map(pathlib.Path, sys.argv[1:])
current = json.loads(note.read_text())
previous_note, = backups.glob("revision.*/previous/_root_sing-box-node.txt")
previous = json.loads(previous_note.read_text())
assert previous_note.stat().st_mode & 0o777 == 0o600
assert previous["vless_reality"]["uuid"] != current["vless_reality"]["uuid"]
assert previous["vless_reality"]["public_key"] != current["vless_reality"]["public_key"]
assert previous["hysteria2"]["password"] != current["hysteria2"]["password"]
PY
node --status
pass

step="uninstall refuses unowned unit and preserves neighbour files and account"
printf 'fixture\n' > /opt/sing-box-node/foreign-file
printf 'fixture\n' > "$base/foreign-file"
cp -a "$unitfile" "$tmp/known-unit"
printf '\n# unmanaged change\n' >>"$unitfile"
reject node --uninstall --purge --confirm
cp -a "$tmp/known-unit" "$unitfile"
systemctl is-active --quiet "$unit"
node --uninstall --confirm
node --uninstall --confirm
[[ ! -e "$unitfile" && ! -e "$core" && -e "$config" && -e "$note" ]]
node --uninstall --purge --confirm
node --uninstall --purge --confirm
[[ ! -e "$config" && ! -e "$note" && ! -e "$base/hy2.key" && -f "$base/.managed" ]]
[[ -f /opt/sing-box-node/foreign-file && -f "$base/foreign-file" ]]
getent passwd sing-box-node >/dev/null
compgen -G "$backups/revision.*/previous/_root_sing-box-node.txt" >/dev/null
pass

step="legacy SS2022 node migrates through the same confirmed force operation"
rm -- "$base/.managed"
install -d -m 0755 -o root -g root /opt/sing-box-node/bin
install -m 0755 "$RUNNER_TEMP/verified-sing-box" "$core"
install -d -m 0750 -o sing-box-node -g sing-box-node /var/lib/sing-box-node
install -m 0644 "$RUNNER_TEMP/legacy-sing-box-node.service" "$unitfile"
python3 - "$tmp" <<'PY'
import base64
import json
import pathlib
import secrets
import sys

temp = pathlib.Path(sys.argv[1])
password = base64.b64encode(secrets.token_bytes(16)).decode()
(temp / "legacy.json").write_text(json.dumps({
    "log": {"disabled": True},
    "inbounds": [{"type": "shadowsocks", "tag": "ss-in", "listen": "127.0.0.1",
                  "listen_port": 18443, "network": "tcp", "method": "2022-blake3-aes-128-gcm",
                  "password": password, "multiplex": {"enabled": True}}],
    "outbounds": [{"type": "direct", "tag": "direct"}],
}))
(temp / "legacy-note").write_text(password)
PY
install -m 0640 -o root -g sing-box-node "$tmp/legacy.json" "$config"
install -m 0600 "$tmp/legacy-note" "$note"
original_uid="$(id -u sing-box-node)"
systemctl daemon-reload
systemctl enable --now "$unit" >/dev/null 2>&1
sha256sum "$unitfile"
step="legacy unit status before migration"
node --status
step="legacy upgrade refuses implicit credential rotation"
reject node "${args[@]}"
step="legacy upgrade is transactional with explicit force"
node "${args[@]}" --force
node --status
[[ "$(id -u sing-box-node)" == "$original_uid" && -f "$base/.managed" ]]
python3 - "$config" "$backups" "$tmp/legacy.json" <<'PY'
import json
import pathlib
import sys

config, backups, legacy = map(pathlib.Path, sys.argv[1:])
assert [item["type"] for item in json.loads(config.read_text())["inbounds"]] == ["vless", "hysteria2"]
assert any(file.read_bytes() == legacy.read_bytes()
           for file in backups.glob("revision.*/previous/_etc_sing-box-node_config.json"))
PY
node --uninstall --purge --confirm
pass

printf 'Completed real systemd and loopback protocol tests.\n'
