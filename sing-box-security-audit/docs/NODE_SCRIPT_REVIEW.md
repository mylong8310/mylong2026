# sb-node.sh 安全审核

审核对象：`sb-node.sh`（配套 `systemd/sing-box-node.service`）  
审核方式：人工阅读 + ShellCheck（warning 及以上）+ 用官方 v1.14.7 二进制做 `sing-box check`（未启动服务，未改防火墙）

## 结论

| 问题 | 结论 |
| --- | --- |
| 有没有后门（隐藏账号、反弹 shell、偷偷外联、写死密钥） | 审核范围内**没有发现** |
| 有没有静默改 SSH / 防火墙 | **没有**这类命令 |
| 能不能保证永远无漏洞 | **不能**。锁定版目前没有未修复的官方 CVE；以后有公告要人工重审 |

## 脚本实际做什么

1. 从 `https://github.com/SagerNet/sing-box/releases/download/v1.14.7/` 下载对应架构包  
2. 比对文件大小和可信 SHA256（与 `mgmt/VERSION.lock` 相同）  
3. 创建不能登录的用户 `sing-box-node`  
4. 随机生成 Shadowsocks 2022 密钥，写入仅 root 和该用户可读的配置  
5. 安装 systemd 服务并启动  
6. 把连接参数写到 `/root/sing-box-node.txt`（权限 600）

节点只监听你指定的端口（默认 `0.0.0.0:8443`），协议是官方 Shadowsocks 2022，仅 TCP。谁拿到密钥，谁就能使用这台 VPS 的出口。密钥不要外传。

## 证据

### 已核对、未发现后门

项目｜sb-node｜版本｜工作区｜文件｜`sb-node.sh`｜行号｜178–190｜证据｜下载 URL 固定为官方 Releases，`curl --proto '=https' --tlsv1.2`，随后 `sha256sum -c`｜风险等级｜无（此项）｜修复建议｜保持钉扎，不要改成 latest｜验证状态｜已核对

项目｜sb-node｜版本｜工作区｜文件｜`sb-node.sh`｜行号｜全文检索 `ufw`/`iptables`/`nft`/`sshd`｜证据｜无防火墙和 SSH 修改命令｜风险等级｜无（此项）｜修复建议｜放行端口由你在云安全组手工做，不要动 22｜验证状态｜已核对

项目｜sb-node｜版本｜工作区｜文件｜`sb-node.sh`｜行号｜131–144、200–204｜证据｜无 `--confirm` 且不是终端时直接拒绝；密钥必须是 16 字节的 base64，没有默认口令｜风险等级｜无（此项）｜修复建议｜不要把密钥贴到聊天｜验证状态｜已核对

项目｜sb-node｜版本｜工作区｜文件｜`systemd/sing-box-node.service`｜行号｜10–24｜证据｜`User=sing-box-node`，`CapabilityBoundingSet=` 为空，`NoNewPrivileges=true`｜风险等级｜无（此项）｜修复建议｜端口保持 ≥1024，这样不需要特权端口能力｜验证状态｜已核对（未在本机启动服务）

项目｜sb-node｜版本｜工作区｜文件｜配置生成逻辑｜行号｜`sb-node.sh` 200–227｜证据｜用官方二进制 `sing-box check` 通过（监听放在临时目录，未 `run`）｜风险等级｜无（此项）｜修复建议｜VPS 上若服务起不来，看 `journalctl -u sing-box-node`｜验证状态｜已核对

### 剩余风险（不是后门，但必须知道）

项目｜SagerNet/sing-box｜版本｜v1.14.7｜文件｜发布包｜行号｜无｜证据｜官方资产没有单独的 GPG/minisign 文件，信任锚是 GitHub Releases digest｜风险等级｜Low｜修复建议｜发现 digest 变化或新安全公告时停止使用并重审｜验证状态｜已核对

项目｜sb-node｜版本｜工作区｜文件｜`systemd/sing-box-node.service`｜行号｜沙箱段｜证据｜未在真实 VPS 上启动，沙箱是否与该版本完全兼容尚未在目标机验证｜风险等级｜待验证｜修复建议｜第一次安装后看服务是否保持 active｜验证状态｜待验证

项目｜节点本身｜版本｜v1.14.7｜文件｜`config.json`｜行号｜运行时生成｜证据｜密钥正确的客户端可以使用这台机器访问公网。这是节点的功能，不是隐藏通道｜风险等级｜取决于密钥是否泄露｜修复建议｜权限保持 640/600；泄露后用 `sudo ./sb-node.sh --force --confirm` 换新密钥｜验证状态｜设计如此

## 在 VPS 上怎么用

```bash
sudo ./sb-node.sh --dry-run
sudo ./sb-node.sh --confirm
sudo ./sb-node.sh --status
sudo ./sb-node.sh --show
sudo ./sb-node.sh --uninstall --confirm
```

换密钥（会先备份旧配置）：

```bash
sudo ./sb-node.sh --force --confirm
```

卸载并删掉密钥文件：

```bash
sudo ./sb-node.sh --uninstall --purge --confirm
```

## 为什么是 Shadowsocks 2022，而不是 VLESS REALITY 或 Hysteria2

书面原始任务没有要求实现 VLESS REALITY 或 Hysteria2。它要求审计 sing-box，并把 `233boy/sing-box`、`missuo/Hysteria2` **只当作安全检查项来源**，不执行、不继承其安装逻辑。随后要求的是一份能在 VPS 上跑的、可审核的自建节点脚本。

本次选择官方文档中的 Shadowsocks 2022（仅 TCP + multiplex），原因是它满足“只信官方包、少权限、少外联、不伪装第三方”：

| 方案 | 不选或选择的原因 |
| --- | --- |
| VLESS REALITY | 需要指定并伪装成外部 TLS 站点。这和原始约束“不把部署用于规避第三方地区限制或账户安全机制”冲突，配置面也更大（密钥、short id、目标站）。 |
| Hysteria2 | 参照项目 `missuo/Hysteria2` 的装法是远程脚本、默认口令、ACME 和伪装站点。协议本身还要证书、通常要 UDP，ACME 会主动访问外部 CA。233boy 的服务单元以 root 运行。这些都不继承。 |
| Shadowsocks 2022 | sing-box 官方入站。不需要域名、证书或伪装站点。高位 TCP 端口即可，systemd 不授予 capability。密钥随机生成，没有默认口令。 |

因此当前 `sb-node.sh` **不包含** VLESS REALITY 或 Hysteria2。若复审要求改协议，应另开一版并重新审计，而不是把参照项目的安装脚本接进来。

## 本次复审测试（未安装、未启动、未改主机、未输出密钥）

记录文件：

- `evidence/node-behavior-tests.txt`
- `evidence/shellcheck-sb-node.txt`
- `evidence/systemd-analyze-node.txt`
- `evidence/sha256-basis.txt`

| 测试 | 结果 |
| --- | --- |
| `--dry-run` 连续两次 | 退出码 0，输出一致。不下载、不安装。 |
| 非 root 下执行安装、卸载、`--show` | 全部退出码 1，停在 root 检查。 |
| 非法端口 0/22/80、非法 listen、未知参数 | 全部退出码 1。 |
| 未安装时 `--status` | 退出码 0，只输出 `未安装 sing-box-node.service`。 |
| 隔离挂载中重复执行安装 | 两次都退出码 1：`已有配置 ...`。下载、写程序、写 unit 都没有发生。占位配置未被改写，其中没有密钥字段。 |
| 隔离环境中 root 且不带 `--confirm`、stdin 关闭 | 退出码 1：`非交互环境必须显式传入 --confirm`。未创建配置目录。 |
| 隔离环境中卸载两次，再 `--purge` | 退出码都是 0。`systemctl` 被替换成本地假命令，没有连到主机 systemd。不带 purge 时配置原样保留；purge 后配置、程序、unit、备注都删除。脚本输出说明 SSH 和防火墙未改动。 |
| 解压阶段失败 | 在不能改属主的隔离用户命名空间里，`tar -xzf` 退出码 2（归档内 uid 1001）。脚本因此停止。`systemctl` 调用次数为 0，没有执行到 `useradd`。这只证明异常退出会停住，不是 useradd 分支的测试。 |
| 主机副作用 | `/etc/passwd` 与 `/etc/group` 的 SHA256 前后一致。当前用户读不了 `/etc/shadow`，所以没有对它做哈希。`/opt/sing-box-node`、`/etc/sing-box-node`、unit、用户、进程都不存在。 |

`--show` 只在非 root 下调用了一次，被 root 检查拒绝。没有读取或打印密钥文件。

ShellCheck 0.9.0：`shellcheck -S warning -x sb-node.sh` 退出码 0；默认级别（含 style/info）退出码也是 0。

`systemd-analyze verify systemd/sing-box-node.service` 只报告 `/opt/sing-box-node/bin/sing-box` 不存在（本机按约束没有安装）。没有其他诊断。`systemd-analyze security` 无法执行：当前环境 PID 1 不是 systemd，且没有启动该服务。因此没有安全评分。评分留到独立复审者在一次性测试机上加载单元后再做。
