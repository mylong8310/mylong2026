# 备份、回滚与版本维护方案

## 备份内容（可验证）

`mgmt/backup.sh`（gate 打开后）生成：

| 项目 | 证据文件 |
| --- | --- |
| 程序版本 | `meta/VERSION`, `meta/sing-box.version.txt`, `meta/sing-box.sha256` |
| 配置 | `config/` |
| 服务单元 | `systemd/sing-box-min.service` |
| 服务状态 | `meta/service-state.txt`（enabled/active/failed） |
| 防火墙快照 | `firewall/inventory.txt`（只读导出，回滚时不自动套用） |
| 包完整性 | `*.tar.gz.sha256`（本地完整性记录） |

## 回滚原则

1. **只回滚本单元**：停止/恢复 `sing-box-min`，不动 `sshd`、DNS、OpenClash、PVE、AWS、MCP。
2. **防火墙**：备份中的 ruleset **仅供人工比对**；自动回滚防火墙会有误杀风险。
3. **SSH 保护**：回滚前保持现有会话；如需测连通，使用第二会话。
4. **验证步骤**：
   - 比对 `meta/VERSION` 与期望版本
   - `systemctl status sing-box-min`（下一阶段）
   - `ss -lntp | grep 18080` 或业务端口
   - 确认 SSH 仍可用

## 回滚命令（下一阶段，需确认）

```bash
export SB_AUDIT_PHASE=0
export SB_MIN_CONFIRM=USER_CONFIRMED_NEXT_PHASE
sudo ./mgmt/backup.sh   # 先备份当前坏状态
sudo ./mgmt/rollback.sh --bundle /var/backups/sing-box-min/sb-min-backup-….tar.gz
# 按需：sudo systemctl start sing-box-min
```

## 版本维护机制

| 规则 | 说明 |
| --- | --- |
| 关注渠道 | https://github.com/SagerNet/sing-box/security 、 releases 、 GHSA |
| 禁止 | 自动拉取 latest；执行远程更新脚本；无审计升级 |
| 发现影响当前版本的漏洞时 | 1) `scripts/fetch-release-meta.sh <new-tag>` 2) 人工比对 digest 3) 更新 `VERSION.lock` 4) 重跑静态审计 5) 用户确认后才部署 |
| 锁定版本 | 当前 `v1.14.7`（stable，非 prerelease） |
| CVE-2023-43644 | 影响 `<1.4.5` / `1.5.0-beta..rc.4`；**锁定版不受影响**（已验证公告范围） |

## 重审触发器

- 新 GHSA / CVE 命中 `<= 1.14.7`
- 官方撤销或替换 `v1.14.7` 资产
- GitHub Releases digest 与 lock 不一致
- 运行环境内核/强制访问控制导致 unit 行为变化
