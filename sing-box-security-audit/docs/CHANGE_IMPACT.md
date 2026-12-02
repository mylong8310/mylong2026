# 权限、网络与系统变更清单

当前阶段（审计门禁）：**不执行下列变更**。下列内容仅描述下一阶段若获用户确认后，最小管理单元可能造成的影响。

## 1. 文件系统

| 路径 | 操作 | 权限目标 | 影响 |
| --- | --- | --- | --- |
| `/opt/sing-box-min/bin/sing-box` | 安装二进制 | `0755 root:root` | 新增程序文件 |
| `/opt/sing-box-min/VERSION` | 写入版本钉 | `0644` | 便于回滚核对 |
| `/etc/sing-box-min/config.json` | 首次安装复制示例 | `0640 root:sing-box-min` | 含业务配置时属敏感 |
| `/var/lib/sing-box-min/` | 状态目录 | `0750 sing-box-min` | 运行时数据 |
| `/etc/systemd/system/sing-box-min.service` | 安装 unit | `0644` | 持久化服务定义 |
| `/var/backups/sing-box-min/` | 备份包 | `0700` 目录，`0600` 包 | 可能含配置机密 |

## 2. 用户与能力

| 变更 | 详情 | 授权要求 |
| --- | --- | --- |
| 系统用户 `sing-box-min` | `useradd --system`，nologin | root |
| AmbientCapabilities | `CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE CAP_SYS_PTRACE CAP_DAC_READ_SEARCH`（对齐官方 unit） | 若仅 loopback 入站，可在下一阶段评估削减 |

## 3. 网络

| 变更 | 默认示例 | 说明 |
| --- | --- | --- |
| 监听 | `127.0.0.1:18080` mixed | 不对外暴露 |
| 出站 | `direct` | 进程可按路由访问网络；需主机既有出站策略约束 |
| 防火墙 | **默认不改** | 见 `mgmt/firewall-plan.sh` |
| AWS SG / PVE / OpenClash / DNS / MCP | **不改** | 门禁明文禁止 |

## 4. systemd

| 操作 | 默认是否执行 | 说明 |
| --- | --- | --- |
| `daemon-reload` | 仅 gate 打开后的 install/rollback | |
| `enable` / `start` | **否** | 需下一阶段显式命令 |
| 影响 SSH | 否 | 单元名隔离，不改 sshd |

## 5. 恢复方式摘要

1. `mgmt/backup.sh` 生成包 → `mgmt/rollback.sh --bundle …`
2. 或 `mgmt/uninstall.sh` 移除本单元
3. 防火墙若曾 `--apply`：按计划删除对应 ufw 规则；云侧规则需云控制台回滚
4. 全程保持既有 SSH 会话；变更前建议另开会话验证
