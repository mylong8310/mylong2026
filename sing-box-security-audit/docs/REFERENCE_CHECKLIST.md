# 第三方安装脚本安全检查项提取

原则：`233boy/sing-box`、`missuo/Hysteria2` 仅作审计参照，**不执行、不继承其安装逻辑**。

参照快照（本地副本哈希见 `vendor-ref/excerpts/SHA256SUMS.local`）：

| 项目 | Commit / 来源 | 文件 |
| --- | --- | --- |
| 233boy/sing-box | `6082f1bf70ed` (main @ 2026-11-02) | `install.sh`, `src/systemd.sh` |
| missuo/Hysteria2 | `f8c6ce9641a0` (main @ 2024-08-28) | `hy2.sh` |
| SagerNet 官方 | tag `v1.14.7` | `release/config/sing-box.service` |
| sing-box.app | fetched 2026-12-02 | `install.sh` |

## 检查项矩阵（提取 → 本方案对策）

| ID | 检查项 | 参照中的反例/正例 | 本最小管理单元对策 |
| --- | --- | --- | --- |
| C01 | 禁止 `curl\|bash` / 远程脚本直执 | missuo 默认 `bash <(curl …)`；官方文档也提供 `curl\|sh` | 仅使用本仓库脚本；下载官方 release 资产 |
| C02 | TLS 证书校验 | 233boy `_wget --no-check-certificate` | `curl --proto '=https' --tlsv1.2`，不禁用校验 |
| C03 | 发布包完整性（可信 SHA256） | 233boy 下载 core 后无 digest 比对 | `VERSION.lock` 钉扎 GitHub Releases API `digest` 并强制比对 |
| C04 | 版本钉扎，禁止自动追 latest | 233boy / missuo / 官方 install.sh 默认可追 latest | `AUTO_UPDATE=false`；人工重审后改 lock |
| C05 | 临时目录安全 | 233boy `mktemp -u` 后再 `mkdir`（TOCTOU） | `mktemp -d` + `chmod 700` |
| C06 | 路径穿越 / 解压逃逸 | Zip Slip 议题需防；tar 解压后定位二进制 | 拒绝 archive 内符号链接二进制；固定文件名 `sing-box` |
| C07 | 最小权限运行用户 | 233boy systemd `User=root`；官方 `User=sing-box` | `User=sing-box-min` + capabilities |
| C08 | systemd 沙箱 | 233boy 部分 Protect*；官方 capabilities 齐全但沙箱较少 | 在官方 capability 集上增加 Protect*/Restrict* |
| C09 | 敏感配置权限 | missuo 明文密码写入 config 并以默认口令提示 | 示例仅 loopback；`config.json` `0640` root:sing-box-min |
| C10 | 禁止回显密钥 | missuo 安装成功后 echo Password | 本单元不生成/打印口令 |
| C11 | 非必要外部通信 | 233boy 请求 `one.one.one.one/cdn-cgi/trace` 取 IP | 管理单元仅访问 `github.com` 下载通道 |
| C12 | 防火墙变更需计划 | 参照脚本常隐式依赖开放端口 / ACME:80 | `firewall-plan.sh` 默认只输出计划，不擅自改规则 |
| C13 | 持久化可控 | missuo `systemctl enable` 在安装流程内完成 | install 不 enable/start；需下一阶段显式操作 |
| C14 | 卸载范围 | missuo 远程 `--remove` + 删用户 | 仅移除本单元前缀/unit；不碰 SSH/DNS/MCP |
| C15 | 命令注入面 | 未引号变量、`eval`、拼接 shell | ShellCheck；参数白名单；禁用动态 eval |
| C16 | 特权端口 | 绑定 <1024 需要 `CAP_NET_BIND_SERVICE` | 记录 capability；示例监听 `127.0.0.1:18080` 无需特权端口 |
| C17 | 异常退出与日志 | Restart 策略不一致 | `Restart=on-failure` + journald；`TimeoutStopSec` |
| C18 | 供应链来源 | 第三方包装脚本混入自身脚本更新 | 只信 `SagerNet/sing-box` releases / 可选官方 apt GPG 源 |

## 明确不继承的行为

1. 不执行 `233boy` / `missuo` / `sing-box.app/install.sh` 安装路径。
2. 不自动开启 NTP、不改 `.bashrc` alias、不静默 `apt/yum install`。
3. 不内置默认业务口令，不打印凭据。
4. 不自动更新到 latest。
