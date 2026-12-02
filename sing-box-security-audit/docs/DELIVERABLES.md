# 交付物对照（V2.0）

| 要求 | 位置 |
| --- | --- |
| 上一阶段工作对照（教学） | `docs/WHAT_WAS_DONE.md` |
| 专属统一管理入口 | `mgmt/sb-min` |
| 官方发布包版本及可信来源 | `mgmt/VERSION.lock`, `docs/AUDIT_REPORT.md` §1, `evidence/release-meta/` |
| 最小管理单元设计及安全审计报告 | `mgmt/`, `systemd/`, `docs/AUDIT_REPORT.md` |
| 已证实问题与待验证问题清单 | `evidence/findings.md` |
| 权限、网络和系统变更清单 | `docs/CHANGE_IMPACT.md` |
| 备份、回滚及版本维护方案 | `docs/ROLLBACK_AND_MAINTENANCE.md` |
| 剩余风险及审核结论 | `docs/AUDIT_REPORT.md` §7–§8 |
| ShellCheck / systemd-analyze 证据 | `evidence/static-scan/` |
| 第三方参照（不执行） | `docs/REFERENCE_CHECKLIST.md`, `vendor-ref/` |

**门禁状态**：等待用户确认后才能进入安装/启服/防火墙变更阶段。
