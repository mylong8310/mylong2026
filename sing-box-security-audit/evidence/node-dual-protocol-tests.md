# 双协议验证记录

## 2026-12-03 出站与权限增补

受测提交 `ff48fc7b3c0b7a4df94813328de0b6c4b88957df`。
amd64、arm64 作业均成功，ShellCheck 0.9.0、systemd 255，安全暴露评分均为 3.2（OK）。
本机另以 ShellCheck 0.11.0 检查。
[Actions 运行 46957359686](https://github.com/mylong8310/mylong2026/actions/runs/46957359686) ·
[amd64 作业](https://github.com/mylong8310/mylong2026/actions/runs/46957359686/job/143735331126) ·
[arm64 作业](https://github.com/mylong8310/mylong2026/actions/runs/46957359686/job/143735330544)

- 两种协议均通过正常 IP 和域名的 TCP/UDP 往返。
- 两种协议均拒绝 loopback、私网、链路本地、云元数据、IPv4 映射 IPv6、指定节点公网地址及解析到受限地址的域名。
- 混合公开与私网地址的域名被拒绝。
- 负向测试前确认隔离目标可直接访问，避免把目标未启动误判为策略拒绝。
- 配置、私钥、证书、客户端凭据和敏感目录的模式放宽后，状态查询与 systemd 启动均被拒绝。
- 密钥文件保留 0640、通过额外 ACL 给无关 UID 授权时，同样被拒绝。
- 正常安装、换钥、失败回滚、旧版迁移与卸载边界复测通过。
- 两架构 Go 扫描仍各有 24 条依赖告警，风险继续保留。

增补 unit 的 SHA256 为
`0fd0d2e6608bb6a687287f153ae5e59172691a0480eb9f74921dc83046af5bae`。
以下表格保留上次双协议实现阶段的历史证据。

## 2026-12-03 新加坡 VPS 受控试部署

- 复用已存在的 Netcatty SSH 会话。Ubuntu 24.04、amd64、glibc 2.39、systemd 255，端口无原服务占用，时钟已同步。
- 部署源码与上述受测提交一致，上传后再次校验脚本和 unit 的 SHA256。
- 官方核心配置检查、实际服务启动及监听检查通过。
- 在目标 VPS 上使用官方核心客户端连接已部署节点，两协议均完成实际公网 HTTPS 请求，出口地址与目标 VPS 一致。
- 两协议均完成到公开 DNS 服务的 UDP 往返，并拒绝本机和元数据目的地。
- 这些客户端连接从 VPS 本机发起。外部 Windows 客户端连接该节点的 TCP/UDP 仍未通过，不能据此认定公网入口已经验收。
- 对试用的 TCP/UDP 8443 添加了独立主机入站规则，仅允许测试来源和 loopback。其余端口沿用现有策略。
- 试用规则暂存于运行中的 nftables。节点已禁用开机自动启动，避免网络策略未持久化时随系统启动。
- HY2 使用七天临时自签证书，客户端显式信任证书。未配置新的 DNS 记录或自动 ACME。
- `libcronet.so` 未出现在当前核心进程的映射中。
- 日志、journal、核心进程 argv 与环境中均未匹配该次生成的凭据。生成证书的临时私钥副本及本机测试客户端配置已清理。
- Go 依赖告警继续保留。云侧端口策略及外部客户端实测正在核对。

| 项目 | 状态 | 证据 |
| --- | --- | --- |
| 原始入站 | 已验证 | 提交 `88dfb56908c7f9da7a9cd5571970313ee46df6ab` 的 `sb-node.sh` 第 200–227 行仅生成 SS2022 TCP。 |
| 双架构锁值 | 已验证 | 从 SagerNet 发布 API 读取 v1.14.7 的 Linux amd64 和 arm64 资产，逐项比对 `mgmt/VERSION.lock` 中的 SHA256 和字节数。 |
| 脚本语法和 ShellCheck | 已验证 | 本机 ShellCheck 0.11.0 与 CI ShellCheck 0.9.0 分别执行；历史运行均无诊断。新修复结果另行记录。 |
| 配套 unit | 已验证静态完整性 | unit 文件 SHA256 为 `c99244867d12c6fbdb16a97baa892f8394c1abc5731de707b52e4d8340bc0c11`，与脚本常量匹配。 |
| systemd 与端到端 | 已验证 | 源码提交 `cfbde315b261c1c16a16ca9c0da195cfcc2f4fd3`，amd64 和 arm64，Ubuntu 24.04.5、systemd 255、Go 1.26.11 核心。两架构通过 `systemd-analyze verify`，`systemd-analyze security --offline=yes` 均为 3.2（OK），并实际启动服务。 |
| 双协议 | 已验证 | 官方 sing-box 客户端以正确凭据分别通过 VLESS + REALITY 和 HY2 请求回环 HTTP，两协议均拒绝错误凭据，HY2 的 UDP 往返通过。 |
| 生命周期 | 已验证 | 拒绝不安全父目录、缺失或篡改的 unit、同名非托管账户、重复安装和不匹配的证书私钥。UDP 端口占用触发首次安装清理和升级回滚。换钥保留私有快照，IPv6 回环监听健康，停止后状态查询返回非零，卸载只移除托管文件。 |
| 密钥输出 | 已验证 | 使用一次性凭据检查安装、错误、`--show`、`--status` 的终端输出及 journal。未匹配该次生成的凭据和 PEM 私钥标记。 |
| 旧版迁移 | 已验证 | 以旧提交的 unit 启动一次性 SS2022 节点。拒绝无 `--force` 的安装，显式迁移后两入站均监听，专用 UID 保留，旧配置存入私有快照。 |
| Go 依赖 | 已完成扫描，有告警 | 每架构 24 条符号级命中，涉及 9 个模块。部署暴露评估见下节。 |
| 新加坡 VPS | 待验证 | 等待部署确认。测试只使用隔离环境、loopback 和一次性凭据。 |

历史 SS2022 记录保留在 `node-behavior-tests.txt` 等原证据文件中。

功能测试、ShellCheck 0.9.0、systemd 验证和 Go 扫描复验均来自同一源码提交。[Actions 运行 46935491568](https://github.com/mylong8310/mylong2026/actions/runs/46935491568) · [amd64 作业](https://github.com/mylong8310/mylong2026/actions/runs/46935491568/job/143655918819) · [arm64 作业](https://github.com/mylong8310/mylong2026/actions/runs/46935491568/job/143655918688)

隔离 VM 的 `/opt` 初始权限是 0777。首轮因此触发了路径防护。随后测试先断言脚本拒绝该权限，再仅在临时 VM 收紧目录权限，结束时恢复其初始模式。脚本本身保持拒绝非安全父目录的行为。

## Go 依赖漏洞

`govulncheck` v1.1.4 以 Go 官方数据库扫描从校验后的官方发布包安装的二进制。两架构符号级命中相同。扫描完成和功能作业通过只表示测试已执行，下面这些依赖告警仍在版本锁的风险范围内。 [Go 官方扫描说明](https://go.dev/doc/security/vuln/) · [完整作业与扫描结果](https://github.com/mylong8310/mylong2026/actions/runs/46935491568)

| 模块 | 二进制内版本 | 公告编号（均为 GO-2026- 前缀） |
| --- | --- | --- |
| `github.com/andybalholm/brotli` | `v1.1.0` | 6888 |
| `golang.org/x/net` | `v0.58.0` | 6866、6860、6617、6612、6611、6610、6603 |
| `github.com/klauspost/compress` | `v1.19.1` | 6865 |
| `google.golang.org/grpc` | `v1.79.1` | 6443、6441、6348、6061、4762 |
| `golang.org/x/crypto` | `v0.55.0` | 6355、6354、5932 |
| `github.com/insomniacslk/dhcp` | `v0.0.0-20260220084031-5adc3eb26f91` | 6237 |
| `golang.org/x/mod` | `v0.38.0` | 6180、6179 |
| `github.com/go-chi/chi/v5` | `v5.2.5` | 5777、5775、5774 |
| `github.com/go-jose/go-jose/v4` | `v4.1.3` | 4945 |

应用配置与上游源码核查的范围见[复审报告](../docs/NODE_SCRIPT_REVIEW.md#版本与已知漏洞)。仍需确认间接调用路径及非 Go 附件的漏洞覆盖，复审状态不构成公网部署许可。
