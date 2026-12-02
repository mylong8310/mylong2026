# 审计发现清单

证据标准：`项目｜版本或Commit｜文件｜行号｜证据｜风险等级｜修复建议｜验证状态`

风险等级：Critical / High / Medium / Low / Info  
验证状态：已证实 / 待验证 / 已缓解（本仓库设计） / 不适用

---

## A. 已证实问题（第三方参照或上游历史，非本单元引入）

### F-001

项目｜233boy/sing-box｜版本或Commit｜`6082f1bf70ed`｜文件｜`install.sh`｜行号｜约 108–111（本地副本 `vendor-ref/excerpts/233boy-install.sh`）｜证据｜`_wget()` 使用 `wget --no-check-certificate`｜风险等级｜High｜修复建议｜禁止禁用 TLS 校验；本方案不复用该逻辑｜验证状态｜已证实（静态阅读）

### F-002

项目｜233boy/sing-box｜版本或Commit｜`6082f1bf70ed`｜文件｜`install.sh`｜行号｜约 186–214（download core）｜证据｜自 GitHub 下载 `sing-box-*-linux-*.tar.gz` 后无与可信 SHA256 比对步骤｜风险等级｜High｜修复建议｜钉扎官方 digest 并强制校验｜验证状态｜已证实

### F-003

项目｜233boy/sing-box｜版本或Commit｜`6082f1bf70ed`｜文件｜`install.sh`｜行号｜约 96–100｜证据｜`tmpdir=$(mktemp -u)` 随后再创建，存在经典 TOCTOU｜风险等级｜Medium｜修复建议｜使用 `mktemp -d`｜验证状态｜已证实

### F-004

项目｜233boy/sing-box｜版本或Commit｜`6082f1bf70ed`｜文件｜`src/systemd.sh`｜行号｜约 20–21｜证据｜`User=root`（`#User=nobody` 被注释）｜风险等级｜High｜修复建议｜使用专用非特权用户 + 必要 capabilities｜验证状态｜已证实

### F-005

项目｜missuo/Hysteria2｜版本或Commit｜`f8c6ce9641a0`｜文件｜`hy2.sh`｜行号｜约 48、92｜证据｜`bash <(curl -fsSL https://get.hy2.sh/)` 远程直执；更新同样远程直执｜风险等级｜Critical｜修复建议｜禁止管道执行远程脚本；本方案不继承｜验证状态｜已证实

### F-006

项目｜missuo/Hysteria2｜版本或Commit｜`f8c6ce9641a0`｜文件｜`hy2.sh`｜行号｜约 54–58、82｜证据｜默认密码 `Hy2Best2024@` 并在成功后 echo 明文密码｜风险等级｜High｜修复建议｜强制自定义密钥、禁止默认口令、禁止回显｜验证状态｜已证实

### F-007

项目｜SagerNet/sing-box｜版本或Commit｜GHSA-r5hm-mp3j-285g / CVE-2023-43644｜文件｜SOCKS inbound（上游历史）｜行号｜N/A（公告级）｜证据｜官方公告：特制请求可绕过 SOCKS 入站用户认证；受影响 `<1.4.5` 与 `1.5.0-beta.1..<1.5.0-rc.5`｜风险等级｜Critical（历史）｜修复建议｜使用 `>=1.4.5` 或 `>=1.5.0-rc.5`；锁定 `1.14.7` 不在影响范围｜验证状态｜已证实（公告）；对锁定版：**不适用（已修复版本线）**

### F-008

项目｜SagerNet/sing-box 文档 / sing-box.app｜版本或Commit｜文档页 Package Manager（2026-12-02 抓取）｜文件｜`install.sh`（`vendor-ref/excerpts/sing-box.app-install.sh`）｜行号｜约 74–88｜证据｜未指定 `--version` 时请求 `/releases/latest` 自动选取版本；脚本本身未内嵌 SHA256 比对｜风险等级｜Medium｜修复建议｜生产使用钉扎版本 + digest；不默认执行该脚本｜验证状态｜已证实（静态）

---

## B. 本最小管理单元静态审计

### F-101

项目｜sing-box-min（本仓库）｜版本或Commit｜工作区审计包 V2.0｜文件｜`systemd/sing-box-min.service`｜行号｜Capability* 段｜证据｜沿用官方 `CAP_SYS_PTRACE` 与 `CAP_DAC_READ_SEARCH`；对仅 loopback mixed 入站可能过宽｜风险等级｜Medium｜修复建议｜下一阶段按实际 inbound（是否 TUN/tproxy/系统解析）削减能力集后重跑 `systemd-analyze security`｜验证状态｜已证实（设计层）；运行时影响待验证

### F-102

项目｜sing-box-min｜版本或Commit｜V2.0｜文件｜`mgmt/download.sh`｜行号｜全文｜证据｜可信 SHA256 来源为 GitHub Releases API `asset.digest`，非独立 GPG/minisign 分离签名文件；release 资产列表中未见 `.sig`/`.asc`｜风险等级｜Low｜修复建议｜可选叠加官方 apt 源 GPG（`https://sing-box.app/gpg.key`）作为第二信任根；或等待上游提供分离签名｜验证状态｜已证实

### F-103

项目｜sing-box-min｜版本或Commit｜V2.0｜文件｜`config/config.example.json`｜行号｜inbounds｜证据｜示例无认证 mixed 入站，但绑定 `127.0.0.1`｜风险等级｜Info｜修复建议｜若改为 `0.0.0.0` 必须加认证并评估暴露面｜验证状态｜已证实

### F-104

项目｜sing-box-min｜版本或Commit｜V2.0｜文件｜`mgmt/install.sh`｜行号｜解压定位二进制｜证据｜`find … -name sing-box | head`；已拒绝符号链接，但仍依赖归档内唯一二进制约定｜风险等级｜Low｜修复建议｜可进一步校验相对路径必须为 `sing-box-${ver}-linux-${arch}/sing-box`｜验证状态｜已证实（残余风险）

---

## C. 待验证问题（无运行时/安装证据，不得认定为已存在漏洞）

### P-001

项目｜SagerNet/sing-box｜版本或Commit｜`v1.14.7`｜文件｜`experimental/clashapi/server_resources.go`（上游 issue #4117 描述）｜行号｜issue 声称约 101–126｜证据｜公开 issue 主张 Zip Slip；维护者侧标记/处理为 spam/非漏洞路径，**无官方 GHSA**｜风险等级｜待定｜修复建议｜默认关闭 Clash API / external UI 下载；不配置 `external_ui_download_url`；待官方明确前保持禁用｜验证状态｜**待验证**（不得记为已确认漏洞）

### P-002

项目｜sing-box-min｜版本或Commit｜V2.0｜文件｜`systemd/sing-box-min.service`｜行号｜Protect*/MemoryDenyWriteExecute｜证据｜额外沙箱可能与未来某些 inbound/插件不兼容｜风险等级｜待定｜修复建议｜下一阶段在测试机 `systemctl start` 后观察 journal｜验证状态｜**待验证**

### P-003

项目｜目标主机（AWS VPS 等）｜版本或Commit｜N/A｜文件｜N/A｜行号｜N/A｜证据｜本阶段未登录、未扫描目标主机现网规则与内核参数｜风险等级｜待定｜修复建议｜用户确认后在授权窗口做只读 inventory｜验证状态｜**待验证**

### P-004

项目｜SagerNet/sing-box｜版本或Commit｜`v1.14.7`｜文件｜全部 Go 依赖｜行号｜N/A｜证据｜本阶段未运行 `govulncheck` / 完整 SBOM CVE 扫描（仅查阅项目 Security Advisories）｜风险等级｜待定｜修复建议｜下一阶段可对发布源码 tag 跑 govulncheck（仍不自动升级）｜验证状态｜**待验证**
