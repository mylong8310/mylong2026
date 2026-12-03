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
- 这些客户端连接从 VPS 本机发起。首次外部 Windows 客户端测试时，云端尚未放行 8443，TCP/UDP 均未通过。后续结果见下面的公网复测记录。
- 对试用的 TCP/UDP 8443 添加了独立主机入站规则，仅允许测试来源和 loopback。其余端口沿用现有策略。
- 试用规则暂存于运行中的 nftables。节点已禁用开机自动启动，避免网络策略未持久化时随系统启动。
- HY2 使用七天临时自签证书，客户端显式信任证书。未配置新的 DNS 记录或自动 ACME。
- `libcronet.so` 未出现在当前核心进程的映射中。
- 日志、journal、核心进程 argv 与环境中均未匹配该次生成的凭据。生成证书的临时私钥副本及本机测试客户端配置已清理。
- Go 依赖告警继续保留。云侧端口策略与外部客户端复测另列如下。

## 2026-12-03 AWS 云防火墙与外部客户端复测

部署的脚本及 unit 保持为受测提交 `ff48fc7b3c0b7a4df94813328de0b6c4b88957df`，
本次未更换核心或重装节点。外部测试客户端使用已校验的官方 Windows amd64
sing-box v1.14.7，读取本机受保护的客户端配置，未输出凭据。

- 已通过真实 AWS 登录会话进入新加坡 Lightsail 实例页，核对实例 `mylongai-sg`、公网地址及运行状态。
- 变更前，云防火墙只有 TCP 22、80。现已增量添加 TCP 8443 和 UDP 8443，各允许三个指定的 IPv4 `/32` 来源；保存后回读规则并看到成功提示。未添加 8443 的 IPv6 放行，未修改原 SSH、HTTP 规则。
- 主机 `inet sing_box_trial` 的来源集合与上述试用来源一致，保留 loopback 放行及其余来源的 8443 拒绝规则。已将当前规则导出到受保护的试用目录，仍未启用开机加载。
- 外部 VLESS + REALITY 客户端成功请求公开 HTTPS 服务，响应中的出口地址与目标 VPS 公网地址一致。请求显式使用 SOCKS 代理并清空 `NO_PROXY` 的影响，避免把直接联网误判为节点成功。
- 同一 VLESS 客户端通过 SOCKS UDP ASSOCIATE 向公开 DNS 服务发送查询，收到事务编号匹配、成功状态及含答案的 DNS 响应。此 UDP 由 VLESS TCP 连接承载，不能用来替代 HY2 的外网 UDP 验证。
- 错误 VLESS 凭据未能完成公开 HTTPS 请求。通过正常 VLESS 客户端访问元数据、本机 SSH 和节点公网 SSH 目的地时，均未收到应用数据。另行确认直接连接节点公网 SSH 和 VPS 本机 SSH 均能收到 SSH 标识，不把目标未启动作为限制策略的成功证据。元数据无响应这一观察不单独证明拒绝原因，策略依据仍包括上面的双架构隔离测试。
- 首次同步 35 秒抓包捕获到来自试用来源的 TCP 8443 流量，未捕获到对应入站 UDP。HY2 的公开 HTTPS 请求在连接阶段超时。Windows 与现有 Ubuntu 测试端另外发送的普通 UDP 探测包同样未在 VPS 上被捕获；一次 STUN 检查也超时。当时尚不能确定具体拦截位置，后续定位与成功结果见下一节。
- HY2 临时自签证书到期时间为 `2026-12-09T20:03:52Z`，即北京时间 `2026-12-10 04:03:52`。客户端继续显式信任证书，未关闭 TLS 验证。
- 测试完成后停止本机临时客户端，保留受保护的配置用于后续复测；VPS 节点保持 active，开机自启保持 disabled。试用来源范围、规则持久化、正式证书与续期仍需在转为长期运行前处理。

[结构化复测结果](node-public-trial-2026-12-03.json)。首次失败记录保留为排障过程，
当前功能状态以紧接的旁路由修复记录为准；已有 Go 依赖告警不因功能通过而消除。

## 2026-12-03 旁路由定位与双协议公网通过

- 先检索并核对[Hysteria 官方超时排障](https://v2.hysteria.network/docs/advanced/Troubleshooting/)、[SagerNet Windows UDP 同类报告 #4237](https://github.com/SagerNet/sing-box/issues/4237)及[OpenClash nftables 绕行案例 #5181](https://github.com/vernesong/OpenClash/issues/5181)。这些材料用于选择对照方法，不直接作为本环境根因证据；当前客户端使用固定 `server_port`，未盲目更换核心或启用端口跳跃。
- 路由核对发现 Windows、Ubuntu 和 PVE 均以 `192.168.1.3` 为默认网关。此前多主机失败不构成多个独立出口失败。
- 在同一台现有机器上构造同源、同目的、同端口的两组普通 UDP 探测，仅分别选择主路由与旁路由作为下一跳；不改主机路由或防火墙配置。VPS 同步抓包：直接经主路由的三个标识包全部到达，经旁路由的三个标识包全部未到达。
- 旁路由现有 OpenClash 将 UDP 标记后送入 TUN。仅在 `inet fw4 openclash_mangle` 首部增加匹配节点公网地址与 UDP 8443 的 `counter return` 规则，使该节点的 HY2 传输直接转发。未关闭 OpenClash，未修改其他目标、端口、默认路由或节点凭据。
- 应用这一条规则后，同一个官方 Windows 客户端立即通过 HY2 请求公开 HTTPS，返回的出口地址与目标 VPS 一致。VLESS 的公开 HTTPS 也复测通过。
- 两协议分别完成公开 DNS 的 UDP 往返，校验 DNS 事务编号、成功状态及答案。错误 HY2 凭据在成功正向对照后未能完成 HTTPS 请求。正常 HY2 客户端访问元数据、本机 SSH 与节点公网 SSH 时均未收到应用数据。
- 规则计数在成功请求后从零增至 38 包。原自定义防火墙脚本已在路由器 root 私有目录备份，新规则段原子写入已有钩子的 `exit 0` 之前。`sh -n`、ShellCheck 0.11.0（`--shell=sh`）及连续两次幂等执行通过，未生成重复规则，也未重启路由器、OpenClash 或 VPS。保存后的 HY2 HTTPS 复测通过。[实际使用的规则片段](router-hy2-direct-rule.sh)
- 主程序、systemd 单元、核心版本及凭据均未因此次网络修复而变化。两种协议的外部功能现已通过；实际手机客户端、路由器重启后的钩子恢复、VPS 入站规则持久化、正式证书与续期仍需按各自范围验证。节点开机自启保持 disabled。

路由器修改前脚本 SHA256：
`7472fc346a94ab466207df481a3169469ade64641f895079e498edef96fc044a`。
修改后 SHA256：
`dc1080b4dca5718d4fafbbe303cd59c1b5206fc705d3952e55f00824a50fcc37`。
回滚备份保留在路由器 `/root/sb-node-routing-20261203/`，只涉及本次节点直连规则。

## 初次双协议实现阶段的历史状态

下表保留首次隔离测试时的状态；其中 VPS“等待部署确认”的表述仅描述该历史阶段，
当前试运行及公网测试以本文件前两节的 2026-12-03 记录为准。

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

## OpenClash 增量合并验收（2026-12-03）

两节点已加入现有顶级机场配置；HBO 残留已移除。当前路由器核心预检、API 加载、各节点延迟及合并后 HTTPS 新加坡出口、Windows 经认证 SOCKS 的 UDP DNS 均通过。模拟旧配置重新生成后与现运行文件 SHA256 一致。真实订阅刷新、重启及 Claude/PVE 业务仍待验证。完整记录见 [node-openclash-merge-2026-12-03.json](node-openclash-merge-2026-12-03.json)。本次未更换 VPS 核心、凭据或现有路由器核心。
