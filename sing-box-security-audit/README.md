# Sing-box 最小化安全审计方案 V2.0

在你自己的 VPS 上安装节点，用这一个脚本：

```bash
sudo ./sb-node.sh --confirm
```

它会安装官方钉扎的 sing-box v1.14.7，随机生成密钥，并以非 root 用户启动。不改 SSH，不改防火墙。装好后你要自己在云安全组放行 TCP 端口（默认 8443）。

审核说明：[`docs/NODE_SCRIPT_REVIEW.md`](docs/NODE_SCRIPT_REVIEW.md)

没有任何脚本能保证“永远没有漏洞”。这份脚本的审核结论是：没有后门、没有默认口令、没有隐藏外联、没有静默改防火墙或 SSH。上游程序若以后出现安全公告，需要人工换版本，不要自动更新。

## 快速结论

- 锁定官方稳定版：**sing-box v1.14.7**
- 可信来源：GitHub Releases + API 资产 `digest`（可信 SHA256）
- CVE-2023-43644 **不影响** 1.14.7
- 第三方一键脚本仅作检查项参照，不执行、不继承

完整报告：[`docs/AUDIT_REPORT.md`](docs/AUDIT_REPORT.md)

## 专属入口

```bash
chmod +x mgmt/sb-min mgmt/*.sh mgmt/lib/*.sh scripts/*.sh
./mgmt/sb-min help
./mgmt/sb-min doctor
./mgmt/sb-min diff-ref          # 参照风险 → 本脚本对策
./mgmt/sb-min download          # 官方包 + 可信 SHA256（不安装）
./mgmt/sb-min plan-firewall --port 8443 --proto udp
```

## 目录

| 路径 | 内容 |
| --- | --- |
| `sb-node.sh` | VPS 上一键安装/启动节点 |
| `docs/NODE_SCRIPT_REVIEW.md` | 这个一键脚本的审核结论 |
| `docs/WHAT_WAS_DONE.md` | 上一阶段做了什么 / 没做什么 |
| `docs/` | 审计报告、变更清单、回滚与维护 |
| `evidence/` | 发现清单与静态扫描输出 |
| `mgmt/sb-min` | 专属统一入口 |
| `mgmt/*.sh` | 下载/安装/备份/回滚等子命令 |
| `systemd/sing-box-min.service` | 硬化 unit |
| `config/config.example.json` | loopback 示例（无密钥） |
| `vendor-ref/excerpts/` | 参照脚本只读副本 |

## 静态审计

```bash
./scripts/audit-static.sh
```

## 下一阶段（需你明确确认审计材料后）

```bash
export SB_AUDIT_PHASE=0
export SB_MIN_CONFIRM=USER_CONFIRMED_NEXT_PHASE
./mgmt/sb-min install --dry-run
# 再按 docs/CHANGE_IMPACT.md 操作；不要跳过 firewall plan
```

## 使用边界

- 不在仓库中存放密码、Token、私钥
- 不自动追 latest，不执行远程更新脚本
- 部署不得用于规避第三方地区限制或账户安全机制
