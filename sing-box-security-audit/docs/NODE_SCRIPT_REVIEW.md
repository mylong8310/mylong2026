# sing-box 双协议节点复审

## 已提交版本的核查结论

原审计分支位于 `cursor/sing-box-security-audit-774b`，两个文件在 `sing-box-security-audit/` 下。引入提交是 [`88dfb56908c7f9da7a9cd5571970313ee46df6ab`](https://github.com/mylong8310/mylong2026/commit/88dfb56908c7f9da7a9cd5571970313ee46df6ab)。

- 旧脚本的 `install_node` 只调用一次 `write_config`。`write_config` 只生成一个入站，类型 `shadowsocks`、方法 `2022-blake3-aes-128-gcm`、传输 `tcp`，启用 multiplex。没有 VLESS、REALITY 或 HY2 的配置生成和启停路径。[入站生成，第 200–227 行](https://github.com/mylong8310/mylong2026/blob/88dfb56908c7f9da7a9cd5571970313ee46df6ab/sing-box-security-audit/sb-node.sh#L200-L227) · [安装入口，第 382–450 行](https://github.com/mylong8310/mylong2026/blob/88dfb56908c7f9da7a9cd5571970313ee46df6ab/sing-box-security-audit/sb-node.sh#L382-L450)
- 旧报告记录了范围判断。把原始交付理解为通用 sing-box 节点，选择配置更少的 SS2022，并因 REALITY 握手目标和 HY2 第三方安装流程而排除两种协议。该判断遗漏了原始双协议要求。官方核心支持独立配置这两种入站，可以让 REALITY 使用自有 TLS 目标、让 HY2 使用预先签发的证书。[旧报告，第 69–81 行](https://github.com/mylong8310/mylong2026/blob/88dfb56908c7f9da7a9cd5571970313ee46df6ab/sing-box-security-audit/docs/NODE_SCRIPT_REVIEW.md#L69-L81) · [VLESS](https://sing-box.sagernet.org/configuration/inbound/vless/) · [REALITY](https://sing-box.sagernet.org/configuration/shared/tls/#reality-fields) · [Hysteria2](https://sing-box.sagernet.org/configuration/inbound/hysteria2/)
- 原先的 dry-run、ShellCheck、用户命名空间和 `sing-box check` 记录仅适用于旧脚本。旧报告说明归档测试在 `tar` 处失败，用户创建未执行，systemd 沙箱未启动。[历史行为测试](../evidence/node-behavior-tests.txt)

## 已实现

本次增补将代理请求先解析域名，再拒绝非公网、保留、链路本地和本机接口地址。
可通过 `--node-address` 额外拒绝云平台 NAT 映射的节点公网地址。DNS 与 REALITY
握手目标的控制连接独立于客户端代理路由。

敏感文件现在要求精确属主、属组和模式，并拒绝额外访问及默认 ACL。
`--status`、`--show` 和安装均核验这些条件。systemd 在启动核心前通过短暂的
root 只读预检调用已安装的 `sb-node --check-permissions`，随后仍以节点专用账户
执行配置检查和核心进程。预检不输出配置内容。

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
- 上游公开公告中的 CVE-2023-43644 / GHSA-r5hm-mp3j-285g 涉及早期 SOCKS 入站，v1.14.7 超出影响范围。脚本的生产配置未启用 SOCKS 或 Clash API external UI。external UI 相关 issue #4117 被上游关闭为 `not planned`，上游公告页无对应 GHSA。 [上游公告](https://github.com/SagerNet/sing-box/security/advisories) · [GHSA-r5hm-mp3j-285g](https://github.com/SagerNet/sing-box/security/advisories/GHSA-r5hm-mp3j-285g) · [上游 #4117](https://github.com/SagerNet/sing-box/issues/4117)
- 对两架构的官方发布二进制以 Go 官方数据库运行 `govulncheck -mode binary`，均在 9 个模块中检出 24 条公告的易受影响符号。数据库结果包含 HTTP/2、gRPC 和压缩库等依赖。二进制模式能识别符号，无法判定该符号在当前配置下的实际调用路径。官方最新稳定版仍是 v1.14.7，锁定版本与资产摘要保持原值，公网部署安全验收保持待验证。 [模块、公告编号和运行证据](../evidence/node-dual-protocol-tests.md#go-依赖漏洞) · [Go 扫描说明](https://go.dev/doc/security/vuln/)
- 按 v1.14.7 源码核对载入路径。此配置实例化原生 VLESS+REALITY、HY2 的 QUIC 服务、direct 出站和 local DNS。VLESS 未配置 HTTP/2 或 gRPC 传输，HY2 使用 HTTP/3，未配置 realm 或伪装。gRPC/xDS、HTTP/2 传输、SSH、DHCP 和 Clash API 没有由节点配置启用的入口，这缩小了候选暴露面。共享依赖、启动和间接路径仍需核查。 [VLESS 入站源码](https://github.com/SagerNet/sing-box/blob/v1.14.7/protocol/vless/inbound.go) · [HY2 入站源码](https://github.com/SagerNet/sing-box/blob/v1.14.7/protocol/hysteria2/inbound.go) · [direct 出站源码](https://github.com/SagerNet/sing-box/blob/v1.14.7/protocol/direct/outbound.go)

## 已验证与待验证

GitHub 托管的 Ubuntu 24.04.5 amd64 和 arm64 两台临时 VM 均通过语法与 ShellCheck、官方制品校验、配置预检、真实 systemd 启停、双协议认证连接、错误凭据拒绝、HY2 UDP 往返、端口冲突回滚、换钥和 IPv6 监听、状态检查及卸载测试。旧版迁移测试使用原提交的 unit 与一次性 SS2022 配置，验证迁移后保留原账户和旧配置快照。systemd 的离线安全评分在两架构均为 3.2（OK）。测试节点和客户端只用 loopback、一次性凭据。 [双协议验证记录](../evidence/node-dual-protocol-tests.md) · [源码测试提交](https://github.com/mylong8310/mylong2026/commit/cfbde315b261c1c16a16ca9c0da195cfcc2f4fd3)

Go 依赖告警的间接可达性和非 Go 附件的独立漏洞覆盖继续保留为待验证项。
本次增补隔离测试的具体结果见验证记录。目标 VPS 的实际试部署结果另行记录，
区分主机内协议验证和外部客户端公网验证。

2026-12-03（北京时间）已在 AWS 控制台核对目标 Lightsail 实例与公网地址。
原云防火墙仅放行 TCP 22、80；现已增量添加 TCP/UDP 8443，均仅允许三个试用
IPv4 `/32` 来源，原规则保持不变。外部 Windows 官方客户端通过 VLESS + REALITY
完成 HTTPS 请求，出口地址与目标 VPS 一致，并完成公开 DNS 的 UDP 往返。
错误 VLESS 凭据未能完成 HTTPS 请求；元数据、本机和节点公网地址目的地均未返回
应用数据。VLESS 承载 UDP 的测试通过，不等同于客户端到服务器的 HY2/QUIC UDP
路径通过。首次 HY2 外部请求超时，随后结合官方排障与 OpenClash 同类案例，
确认原测试端均经过同一旁路由。同源同目的对照中，直接经过主路由的三个 UDP 包
全部到达，经过旁路由的三个全部未到达。仅为节点 UDP 8443 添加 OpenClash
转发前直连规则后，原 Windows 客户端的 HY2 HTTPS、公开 DNS UDP 往返及错误
凭据拒绝均通过，VLESS 保持正常。规则已写入原 OpenClash 自定义防火墙钩子，
保留原文件备份，语法及重复执行检查通过；未重启路由器或代理服务。
节点仍为受控试运行，开机自启禁用，
主机试用规则尚未持久化。HY2 临时证书于北京时间 2026-12-10 04:03:52 到期。
[公网复测记录](../evidence/node-dual-protocol-tests.md#2026-12-03-aws-云防火墙与外部客户端复测) ·
[结构化结果](../evidence/node-public-trial-2026-12-03.json)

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

## 2026-12-03 OpenClash 增量合并补充

现有 192.168.1.3 的“顶级机场”源/运行 YAML 已加入 SG-VLESS、SG-SY2。关闭旧 codex_hbo 覆写模块，清除 HBO固定 组和 16 条规则；保留其他机场分流和旁路由前置设置。未改动 VPS 的 sing-box 可执行文件或凭据（部署来源仍为 ff48fc7b3c0b7a4df94813328de0b6c4b88957df）。

路由器使用其原有 Mihomo Meta alpha-smart-gdaf3ad0，未安装或替换核心。候选配置预检、API 加载/节点读回、两节点分别延迟检查和经合并后 HTTP 代理访问 HTTPS 均通过，出口相同为 18.136.52.0 / SG。Windows 经路由器受认证 SOCKS 的 UDP DNS，两节点均核对事务号、成功响应和有效回答通过。新增 shell 片段通过 ShellCheck 0.11.0，Ruby 语法通过；原有钩子模板的 SC2034/SC2046 警告未作为本次新增问题处理。

旧配置经现有生成钩子重新生成后，与当前合并文件 SHA256 完全相同并通过核心检查；真实订阅自动刷新和重启恢复仍待验证。完整 YAML 与二维码仅交付 NAS，GitHub 只保存脱敏证据和无凭据的小型合并脚本。

当前 AI固定 仍为德国机场 fallback；本次并未迁移 Claude。checkCC 当前 Chrome 检测为 AE 出口，不能代表 SG/PVE。Cloudflare 已部署的 sublink-worker 静态复查发现 HY2 指纹未保留、insecure="0" 被错误转换、生成 Clash 时强制跳过证书验证，本次未使用该转换器。PVE 已有运行中的 Claude VM106，本次未安装或注册。

详见 [本次合并测试证据](../evidence/node-openclash-merge-2026-12-03.json)、[合并脚本](../evidence/router-sg-node-merge.rb) 与 [钩子片段](../evidence/router-sg-node-hook.sh)。待验证项单独列于证据，不能将连通性通过解释成长期运行或 Claude 账号验收通过。

### 面板可见性与当前连接复核

SG 节点原在顶级机场第 35/36 项，已提至自动选择、故障转移后的第 3/4 项。仅改变该组显示顺序，保留原选中项；核心预检、API 顺序读回及重新生成/幂等检查通过。当前两节点的电脑真实 HTTPS 和路由器指定出站 HTTPS GET 通过；另在 SG-VLESS 实际观察到 23 条有下载流量的连接和 SG 出口。用户反馈的失败尚未复现，手机/具体业务仍待补充验证；AI固定 仍走德国机场。详见同份 JSON 的 visibility_adjustment 与 current_connectivity_followup，不将缓存 alive 状态当作用户验收。
