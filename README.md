# Agent Alert Notify

这个仓库是 Claude Code 与 Codex 完成提醒系统的唯一源码目录。仓库中的脚本会在 Claude Code 或 Codex 完成一轮工作时，将对话标题和最后回复发送给 Hammerspoon，并在 macOS 顶部显示可点击的卡片提醒。

## 这套仓库解决的问题

本仓库把原本散落在 `~/.local/bin/`、`~/.hammerspoon/`、`~/.claude/` 与 `~/.codex/` 的完整业务代码收回到一个可 Git 管理的位置。外部位置只保留工具硬性要求的符号链接、一个 Hammerspoon 加载指针和两份配置中的调用地址。

```text
Claude Code / Codex 配置
          │
          ▼
~/.local/bin/*（5 个符号链接）
          │
          ▼
本仓库 bin/ 与 hammerspoon/（唯一业务源码）
          │
          ▼
Hammerspoon 顶部卡片与系统提示声
```

## 在新 Mac 上使用

1. 安装 Claude Code、Codex、Hammerspoon、Python 3，并启动一次 Hammerspoon。
2. 克隆本仓库到任意本地目录，例如 `~/Documents/agent-alert-notify`。
3. 将 [`prompts/NEW_MAC_SETUP.md`](prompts/NEW_MAC_SETUP.md) 的全文发送给 Claude Code 或 Codex。
4. 让 AI 先执行只读检查，再执行 `./scripts/install.sh`，最后按文档安全合并 Claude 与 Codex 的配置。

完整步骤、回滚方法和故障排查位于 [`docs/INSTALL.md`](docs/INSTALL.md)。

## 日常维护

你应该只修改这个仓库中的文件，然后运行 `./scripts/install.sh` 使符号链接和 Hammerspoon 加载指针保持正确。你不需要再运行备份脚本，因为本仓库已经是源码本体，而不是备份副本。

```bash
./scripts/doctor.sh
./scripts/test.sh
./scripts/install.sh
agent-alert-sound status
```

## 仓库结构

```text
bin/                 可执行的唯一业务代码
hammerspoon/         Hammerspoon 卡片渲染逻辑
scripts/             安装、诊断与轻量验证脚本
docs/                原理、安装、回滚与排障文档
prompts/             给 Claude Code 和 Codex 的迁移提示词
config-examples/     可审阅、不可直接覆盖的配置示例
```
