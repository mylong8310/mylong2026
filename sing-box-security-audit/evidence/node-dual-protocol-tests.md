# 双协议验证记录

| 项目 | 状态 | 证据 |
| --- | --- | --- |
| 原始入站 | 已验证 | 提交 `88dfb56908c7f9da7a9cd5571970313ee46df6ab` 的 `sb-node.sh` 第 200–227 行仅生成 SS2022 TCP。 |
| 双架构锁值 | 已验证 | 从 SagerNet 发布 API 读取 v1.14.7 的 Linux amd64 和 arm64 资产，逐项比对 `mgmt/VERSION.lock` 中的 SHA256 和字节数。 |
| 脚本语法和 ShellCheck | 已验证 | ShellCheck 0.11.0，`shellcheck -x sb-node.sh scripts/test-node-isolated.sh` 退出码 0，无诊断。 |
| 配套 unit | 已验证静态完整性 | unit 文件 SHA256 为 `c99244867d12c6fbdb16a97baa892f8394c1abc5731de707b52e4d8340bc0c11`，与脚本常量匹配。 |
| systemd 与端到端 | 待验证 | 已提交 `scripts/test-node-isolated.sh` 和 GitHub Actions 工作流，待核对对应提交的两架构执行结果。 |
| 新加坡 VPS | 待验证 | 等待部署确认。测试只使用隔离环境、loopback 和一次性凭据。 |

历史 SS2022 记录保留在 `node-behavior-tests.txt` 等原证据文件中。
