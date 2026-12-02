# sing-box 双协议节点复审

## 已提交版本的核查结论

原审计分支位于 `cursor/sing-box-security-audit-774b`，两个文件在 `sing-box-security-audit/` 下。引入提交是 [`88dfb56908c7f9da7a9cd5571970313ee46df6ab`](https://github.com/mylong8310/mylong2026/commit/88dfb56908c7f9da7a9cd5571970313ee46df6ab)。

- 旧脚本的 `install_node` 只调用一次 `write_config`。`write_config` 只生成一个入站，类型 `shadowsocks`、方法 `2022-blake3-aes-128-gcm`、传输 `tcp`，启用 multiplex。没有 VLESS、REALITY 或 HY2 的配置生成和启停路径。[入站生成，第 200–227 行](https://github.com/mylong8310/mylong2026/blob/88dfb56908c7f9da7a9cd5571970313ee46df6ab/sing-box-security-audit/sb-node.sh#L200-L227) · [安装入口，第 382–450 行](https://github.com/mylong8310/mylong2026/blob/88dfb56908c7f9da7a9cd5571970313ee46df6ab/sing-box-security-audit/sb-node.sh#L382-L450)
- 旧报告记录了范围判断。把原始交付理解为通用 sing-box 节点，选择配置更少的 SS2022，并因 REALITY 握手目标和 HY2 第三方安装流程而排除两种协议。该判断遗漏了原始双协议要求。官方核心支持独立配置这两种入站，可以让 REALITY 使用自有 TLS 目标、让 HY2 使用预先签发的证书。[旧报告，第 69–81 行](https://github.com/mylong8310/mylong2026/blob/88dfb56908c7f9da7a9cd5571970313ee46df6ab/sing-box-security-audit/docs/NODE_SCRIPT_REVIEW.md#L69-L81) · [VLESS](https://sing-box.sagernet.org/configuration/inbound/vless/) · [REALITY](https://sing-box.sagernet.org/configuration/shared/tls/#reality-fields) · [Hysteria2](https://sing-box.sagernet.org/configuration/inbound/hysteria2/)
- 原先的 dry-run、ShellCheck、用户命名空间和 `sing-box check` 记录仅适用于旧脚本。旧报告说明归档测试在 `tar` 处失败，用户创建未执行，systemd 沙箱未启动。[历史行为测试](../evidence/node-behavior-tests.txt)

## 已实现

| 项目 | 实现 |
| --- | --- |
| 双协议 | 同一个 `sb-node.sh`、官方核心、配置和 systemd 单元。VLESS 使用 REALITY 与 `xtls-rprx-vision`，HY2 使用 QUIC 和证书校验。默认 TCP 与 UDP 同为 8443，可分别设端口。 |
| 密钥输出 | 安装仅显示连接文件路径，`--show` 仅显示协议、地址和端口，`--status` 核对 systemd 和端口。客户端凭据只写入 `/root/sing-box-node.txt`（JSON，0600），REALITY 私钥只在服务配置与受保护历史快照中。服务 stdout/stderr 和应用日志关闭，systemd 生命周期事件仍可查。 |
| 供应链、配套文件 | HTTPS 官方 GitHub Releases，固定 v1.14.7，双架构精确大小和 SHA256 校验。只从校验后的包提取两个精确名称的常规文件 `sing-box`、`libcronet.so`，核对核心版本。配套 unit 必须存在且匹配固定 SHA256，无回退模板。 |
| 最小权限 | 核验本地专用用户和组、系统 UID/GID、nologin、密码锁定、无额外组或成员。systemd 空 capabilities、NoNewPrivileges、只读程序和配置、限制设备和命名空间。 |
| 配置和回滚 | 私有暂存，校验 HY2 名称、有效期、用途及私钥匹配，再用官方核心运行 `check`。按目标目录创建临时文件，设置权限后原子重命名。变更持锁。普通错误与可捕获信号触发回滚，恢复原文件和启用状态，原服务此前处于 active 时重新启动并核对进程和端口。 |
| 卸载边界 | 验证托管标记、路径、unit 来源和覆盖文件，停止服务后只删除已知托管文件。保留目录中的其他内容。普通卸载保留当前配置。加 `--purge` 清除当前配置、TLS 证书及密钥、客户端凭据，保留托管标记、专用账户及历史备份。 |
| 服务状态 | `Type=exec`，启动前由服务账户再次运行 `check`，脚本核对同一 MainPID 连续处于 active 且持有预期 TCP/UDP 监听。未安装、已停止或监听不符返回非零。 |
| 旧版迁移 | 以已知旧 unit SHA256 和旧配置特征识别 SS2022。对留有原配置的节点必须用 `--force`，先保存回滚快照。成功后需要更新客户端凭据与协议。 |

## 版本与已知漏洞

- 2026-12-03（北京时间）复查 SagerNet 发布页和 Release API。v1.14.7 为 stable，官方 amd64、arm64 资产的尺寸与 SHA256 均匹配现有 `mgmt/VERSION.lock`，继续使用原锁。官方通用 Linux 包随附 `libcronet.so`，同目录安装。运行目标是 Linux、systemd、Bash、Python 3、OpenSSL 和 iproute2。 [官方发布](https://github.com/SagerNet/sing-box/releases/tag/v1.14.7) · [发布 API](https://api.github.com/repos/SagerNet/sing-box/releases/tags/v1.14.7) · [构建与配套库](https://sing-box.sagernet.org/installation/build-from-source/)
- 上游公开公告中的 CVE-2023-43644 / GHSA-r5hm-mp3j-285g 涉及早期 SOCKS 入站，v1.14.7 超出影响范围。脚本的生产配置未启用 SOCKS 或 Clash API external UI。上游 #4117 是 issue，单列为未裁定问题。公告核查限于公开信息和本次功能范围。 [上游公告](https://github.com/SagerNet/sing-box/security/advisories) · [GHSA-r5hm-mp3j-285g](https://github.com/SagerNet/sing-box/security/advisories/GHSA-r5hm-mp3j-285g) · [上游 #4117](https://github.com/SagerNet/sing-box/issues/4117)

## 已验证与待验证

[双协议验证记录](../evidence/node-dual-protocol-tests.md) 跟踪具体执行结果和提交。GitHub 托管 VM 用 loopback 和一次性凭据，运行配置预检、真实 systemd、两个客户端通路、端口冲突回滚及卸载测试。公网连通性、运营商 UDP、目标机 systemd 与现有服务兼容性须等部署获得确认后验证。

## 未实现

脚本没有自动更新、外部 ACME、证书自动续期或自动修改 SSH、防火墙、云安全组、DNS 的流程。它没有开放旧 SS2022 入站。SIGKILL、断电和磁盘损坏仍可能要求从私有快照人工恢复。历史备份仍可能含旧凭据，由管理员按留存要求单独清理。

## 操作参数

下面是交付样例。需要先获得部署确认，准备专属 REALITY TLS 目标和匹配 HY2 域名的证书。HY2 证书链与未加密 PEM 私钥保留在受控位置，续期后通过受审计的 `--force` 重新安装，客户端同步更换凭据。

```bash
./sb-node.sh --dry-run --port 8443 --hy2-port 8443
sudo ./sb-node.sh --confirm --port 8443 --hy2-port 8443 \
  --reality-target tls.example.net --reality-server-name tls.example.net \
  --hy2-server-name hy2.example.net \
  --hy2-cert /path/to/fullchain.pem --hy2-key /path/to/privkey.pem
sudo ./sb-node.sh --status
sudo ./sb-node.sh --show
```

客户端使用节点公网地址。VLESS 客户端按受保护文件中的 SNI、UUID、flow、public key 和 short ID 配置 REALITY，使用支持 REALITY 的客户端 TLS 实现。HY2 客户端使用对应 SNI 和密码，并维持 TLS 验证。按最终监听设置分别审核 TCP 和 UDP 的云安全组与防火墙放行。
