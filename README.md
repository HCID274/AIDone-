# Agent Alert Notify

这个仓库是 Claude Code 与 Codex 完成提醒系统的唯一源码目录。仓库中的脚本会在 Claude Code 或 Codex 完成一轮工作时，将对话标题和最后回复发送给 Hammerspoon，并在 macOS 顶部显示可点击的卡片提醒。

## 这套仓库解决的问题

本仓库把原本散落在 `~/.local/bin/`、`~/.hammerspoon/`、`~/.claude/` 与 `~/.codex/` 的完整业务代码收回到一个可 Git 管理的位置。外部位置只保留工具硬性要求的符号链接、一个 Hammerspoon 加载指针和两份配置中的调用地址。

```text
Claude Code / Codex 配置
          │
          ▼
~/.local/bin/*（4 个符号链接）
          │
          ▼
本仓库 bin/ 与 hammerspoon/（唯一业务源码）
          │
          ▼
Hammerspoon 顶部卡片与系统提示声
```

## 提醒的触发规则

- Claude Code 每次回复完成（Stop）或等待确认（Notification）弹一张卡。
- Codex 每轮**主对话**完成弹一张卡；同一对话内派发的**子 agent 完成不会弹卡**，避免一次对话里多个子 agent 逐个结束造成刷屏。判定依据是 Codex 状态库 `~/.codex/sqlite/state_5.sqlite` 中 `threads.thread_source` 列（`subagent` 即子 agent 线程）；读取时连同 WAL 拷贝到临时文件再查，以覆盖刚派发、尚未落盘的子 agent。查询失败时按“主对话”放行，宁可偶尔多弹也不漏报真实完成。
- Codex 内部生成标题的后台回合同样不弹卡，只用于回填卡片顶部的真实标题。

## 在新 Mac 上使用

1. 安装 Claude Code、Codex、Hammerspoon 和 `uv`，并启动一次 Hammerspoon。
2. 克隆本仓库到任意本地目录，例如 `~/Documents/agent-alert-notify`。
3. 将 [`prompts/NEW_MAC_SETUP.md`](prompts/NEW_MAC_SETUP.md) 的全文发送给 Claude Code 或 Codex。
4. 让 AI 先执行 `./scripts/setup-python.sh`、`./scripts/test.sh` 和 `./scripts/install.sh`，最后按文档安全合并 Claude 与 Codex 的配置。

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
