# Sing-box 最小化安全审计方案 V2.0 — 审计报告

本文件保留 V2.0 初始审计记录。VLESS + REALITY、Hysteria2 和隔离运行结果见[双协议节点复审](NODE_SCRIPT_REVIEW.md)。

**审计日期（UTC）**：2026-12-02  
**阶段门禁**：仅源码获取、静态分析、安全审计。未安装、未启动服务、未修改 AWS VPS / PVE / OpenClash / DNS / 防火墙 / MCP。  
**用途边界**：本材料用于安全加固与运维可控部署评审；不得用于规避第三方地区限制或账户安全机制。不得在材料或配置中写入真实密码、Token、私钥。

---

## 1. 官方发布包版本及可信来源

| 项 | 值 |
| --- | --- |
| 项目 | [SagerNet/sing-box](https://github.com/SagerNet/sing-box) |
| 锁定版本 | **1.14.7**（tag `v1.14.7`） |
| 通道 | GitHub Releases **stable**（`prerelease=false`） |
| 发布时间 | 2026-12-01T11:44:16Z |
| 发布页 | https://github.com/SagerNet/sing-box/releases/tag/v1.14.7 |
| 安全页 | https://github.com/SagerNet/sing-box/security |
| 同日存在预发布 | `v1.15.0-alpha.16`（**不采用**） |

### 1.1 推荐资产（通用 Linux 静态包）

| Arch | 文件 | 可信 SHA256（GitHub Releases API `asset.digest`） |
| --- | --- | --- |
| amd64 | `sing-box-1.14.7-linux-amd64.tar.gz` | `f75e976ec0159c7d4734708d66247303a3f5c923614aa37c5764bfd82e57b97a` |
| arm64 | `sing-box-1.14.7-linux-arm64.tar.gz` | `281d1ac13395622b14c79db146403fdae6d16b1eb7ac421dfbc29e55a6e0d54a` |

完整钉扎见 `mgmt/VERSION.lock`。

### 1.2 信任说明

1. **可信来源**：仅 `https://github.com/SagerNet/sing-box/releases/...`（及官方文档列出的 `deb.sagernet.org` + `sing-box.app/gpg.key`，本单元默认走 GitHub 资产）。
2. **SHA256 规则**：与 GitHub Releases API 提供的 `digest` 比较。自行 `sha256sum` 只能证明“文件未在本地被改”，**不能单独**证明来源可信。
3. **分离签名**：该 tag 资产列表未见 `.asc`/minisign；属残余供应链风险（F-102）。
4. **不信任**：第三方一键脚本、镜像站、未审计 CDN 二道分发。

### 1.3 系统兼容性（设计目标）

- OS：Linux + systemd  
- Arch：amd64 / arm64  
- 优先官方 **static** `linux-<arch>.tar.gz`，降低 glibc 版本耦合  
- 未在本阶段对具体 VPS 做探测（P-003）

### 1.4 已知 CVE / 公告

| ID | 严重级 | 影响范围 | 与 1.14.7 |
| --- | --- | --- | --- |
| CVE-2023-43644 / GHSA-r5hm-mp3j-285g | Critical | SOCKS 入站认证绕过；`<1.4.5` 等 | **不受影响** |
| 其他官方 GHSA | — | 截至审计日 Security Advisories 仅见上述一条 | 无新增已发布公告 |

Issue #4117（external UI Zip Slip 主张）**无官方 GHSA**，记为待验证（P-001）；配置上默认不启用 Clash API external UI 下载。

---

## 2. 最小管理单元设计

路径前缀：`/opt/sing-box-min`，配置：`/etc/sing-box-min`，单元：`sing-box-min.service`。

| 组件 | 作用 | 审计门禁 |
| --- | --- | --- |
| `mgmt/VERSION.lock` | 钉扎版本与可信 digest | 只读 |
| `mgmt/download.sh` | HTTPS 下载 + 强制 SHA256 | 允许（只读供应链取证） |
| `mgmt/install.sh` | 安装二进制/单元 | **拒绝**，除非 `SB_AUDIT_PHASE=0` 且确认口令 |
| `mgmt/backup.sh` / `rollback.sh` / `uninstall.sh` | 备份回滚卸载 | 同上 |
| `mgmt/firewall-plan.sh` | 防火墙影响说明 | 默认只打印；`--apply` 同样受门禁 |
| `systemd/sing-box-min.service` | 硬化 unit（官方 capability + 额外沙箱） | 不加载到系统 |
| `config/config.example.json` | loopback mixed 示例，无密钥 | — |
| `scripts/audit-static.sh` | ShellCheck + systemd-analyze verify | 本阶段执行 |

设计对照检查项见 `docs/REFERENCE_CHECKLIST.md`。

### 2.1 关键控制摘要

- 非 root 用户 `sing-box-min`
- `NoNewPrivileges` + Protect* + RestrictAddressFamilies
- 配置 `0640`
- 不 enable/start、不改防火墙、不拉远程更新脚本

### 2.2 静态工具

- ShellCheck：https://github.com/koalaman/shellcheck  
- systemd-analyze：https://www.freedesktop.org/software/systemd/man/latest/systemd-analyze.html  
- **工具不能替代人工审计**；人工结论以 `evidence/findings.md` 为准。

---

## 3. 已证实问题与待验证问题

详见 `evidence/findings.md`。

- **已证实（参照/历史）**：F-001 … F-008  
- **已证实（本单元设计）**：F-101 … F-104  
- **待验证**：P-001 … P-004  

---

## 4. 权限 / 网络 / 系统变更清单

见 `docs/CHANGE_IMPACT.md`。当前阶段变更集 = **空**（仅本 git 仓库内新增审计材料）。

---

## 5. 备份、回滚及版本维护

见 `docs/ROLLBACK_AND_MAINTENANCE.md`。

---

## 6. systemd 人工安全审阅（对照官方 unit）

官方 `v1.14.7` `release/config/sing-box.service`：

- `User=sing-box`
- Capabilities：`CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE CAP_SYS_PTRACE CAP_DAC_READ_SEARCH`
- 缺少多项 Protect*/NoNewPrivileges

本单元 `sing-box-min.service`：保留官方能力集以降低功能回归风险，并增加沙箱与 `ExecStartPre=… check`。  
`systemd-analyze security` 需加载单元后才能打分 → 本阶段记入 P-002，仅执行 `systemd-analyze verify`。

---

## 7. 剩余风险

1. GitHub 资产无分离签名，信任锚定在 GitHub Releases digest（F-102）。  
2. 能力集可能过宽（F-101）。  
3. 目标主机现状未知（P-003）。  
4. 未做完整依赖 govulncheck（P-004）。  
5. 额外沙箱与真实业务配置的兼容性未知（P-002）。  
6. Clash API / external UI 相关主张未有官方确认（P-001）——默认禁用相关功能。

---

## 8. 审核结论

| 结论项 | 结果 |
| --- | --- |
| 可锁定的官方稳定版 | **v1.14.7** |
| 是否发现锁定版已被公告的未修复 CVE | **否**（就官方 GHSA 而言） |
| 第三方一键脚本是否可直接采用 | **否** |
| 最小管理单元是否通过本阶段静态门禁 | 以 `evidence/static-scan/` 与人工 findings 为准 |
| 是否允许进入安装/启服/改防火墙阶段 | **否**，须用户书面确认本审计包后 |

**结论**：在“仅信官方渠道、钉扎 v1.14.7、强制可信 SHA256、禁用远程一键脚本、systemd 非 root + 沙箱、防火墙变更先计划后授权、可验证回滚、禁止自动更新”的约束下，本 V2.0 审计包可作为下一阶段实施的输入基线。在用户确认前，保持执行门禁。
