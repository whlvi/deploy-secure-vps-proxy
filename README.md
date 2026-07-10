# deploy-secure-vps-proxy

面向 Codex 的安全 VPS 代理部署 skill。目标是让新用户只提供自有 VPS 的公网 IP 与 root 密码/SSH 密钥，其余工作由 Codex 完成：联网刷新客户端兼容性、只读预检、部署、证书续期、客户端配置生成和分层自检。

> 本项目只应用于你拥有或获授权管理的 VPS。没有任何协议能够保证永久不被识别或封锁；速度也必须根据真实线路测试。

## 默认 Apple 兼容方案

| 协议 | 监听 | 当前客户端用途 |
|---|---|---|
| VLESS + REALITY + Vision | TCP 443 | Loon、Quantumult X、Egern 主线路 |
| Hysteria2 + 可信 IP/域名证书 | UDP 443 | Loon、Egern、Surge 移动/弱网线路 |
| AnyTLS + 可信 IP/域名证书 | TCP 8443 | Loon、Quantumult X、Egern、Surge TCP 兜底 |

兼容矩阵不是硬编码承诺。skill 会在每次部署前读取官方文档；仓库还提供每周上游检查工作流，用于发现客户端语法或协议支持变化。

## 安装

### 通过 Codex

将仓库上传后，可以让 Codex 执行：

```text
Use $skill-installer to install the skill from
https://github.com/whlvi/deploy-secure-vps-proxy/tree/main/skills/deploy-secure-vps-proxy
```

### 手动安装

```bash
git clone https://github.com/whlvi/deploy-secure-vps-proxy.git
cd deploy-secure-vps-proxy
./scripts/install.sh
```

已有同名 skill 时，安装器默认停止。确认需要备份并替换后使用：

```bash
./scripts/install.sh --replace
```

## 使用

在 Codex 中说：

```text
使用 $deploy-secure-vps-proxy，帮我在自有 VPS 上部署适配最新版
Loon、Quantumult X、Egern 和 Surge 的 apple-auto 节点。
```

正常的新 VPS 只需要公网 IP 和 root 密码/密钥。非 22 SSH 端口、已有网站/代理、自定义防火墙、私网地址或旧系统会触发额外确认。

密码仅通过交互或 `SSHPASS` 环境变量传入 SSH，不写入参数、配置或日志。请勿把 VPS 密码、SSH 私钥、节点密钥或完整配置提交到 GitHub Issue。

## 本地验证

```bash
./scripts/validate.sh
```

验证内容包括：

- skill frontmatter 与目录结构；
- Shell/Python 语法；
- `apple-auto` 四客户端输出矩阵；
- 私密输出文件权限；
- 危险 SSH 选项和常见密钥模式扫描；
- 可选 ShellCheck。

联网检查官方兼容性：

```bash
python3 skills/deploy-secure-vps-proxy/scripts/check_upstream_compatibility.py --format markdown
```

创建可发布压缩包和 SHA-256 校验文件：

```bash
./scripts/package-release.sh
```

推送与 `VERSION` 一致的 `v*` 标签后，GitHub Actions 会自动验证并创建 Release。

## 安全边界

- 默认无公开管理面板。
- 变更前展示计划并等待确认。
- 新配置先验证，失败后恢复旧配置。
- 标准 TLS 使用可信证书，不生成 `insecure=1` 配置。
- 不自动修改 SSH 登录方式，不擅自启用或重写整套防火墙。
- 不把服务端测试冒充为 iPhone/Mac 端到端成功。

安全问题请按 [SECURITY.md](SECURITY.md) 私下报告。

## 面向大众的后续路线

首版优先保证可审计性。下面能力值得后续增加，但需要独立设计和测试：

- 安全更新与凭据轮换子命令；
- 明确确认、精确回滚的卸载器；
- 多用户/多设备独立凭据和单用户撤销；
- 二维码与 iOS 一键导入（仍不得公开托管订阅密钥）；
- 更多发行版和云厂商防火墙只读诊断；
- 真实设备测试结果导入和按线路自动选主/备协议；
- 中英文输出与无障碍说明。

## 许可证

本项目使用 [Apache License 2.0](LICENSE)。
