# 新 Mac 安装任务提示词

请把下方内容完整发送给 Claude Code 或 Codex。

```text
我已经克隆了一个 macOS AI 完成提醒仓库。请你把这个仓库配置为唯一源码目录，并且严格按照下面的边界完成工作。

仓库根目录是当前工作目录。你必须先阅读 README.md、docs/INSTALL.md、config-examples/claude-hooks.json、config-examples/codex-notify.toml 和 scripts/install.sh，再检查 ~/.claude/settings.json、~/.codex/config.toml、~/.hammerspoon/init.lua 与 ~/.local/bin/ 的现状。

你必须先汇报将要改动的外部文件和每个改动的目的。你只能在确认 Hammerspoon、uv、Claude Code 与 Codex 的实际路径后继续。

你必须先运行 ./scripts/setup-python.sh，再运行 ./scripts/test.sh 和 ./scripts/install.sh。Python 3.10 必须由 uv 管理，并且虚拟环境必须位于仓库的 .venv 目录；你不得替换 macOS 的 /usr/bin/python3。安装脚本只允许建立符号链接和 Hammerspoon 最小加载器，所有完整业务逻辑必须继续留在仓库中。

你必须安全合并 Claude Code 配置：保留已有 JSON 字段和已有 hooks，并为 Stop 与 Notification 增加指向 ~/.local/bin/claude-agent-alert 的 command hook。你不得覆盖整个 settings.json。

你必须安全合并 Codex 配置：你需要读取现有 notify 设置，并且保留已有通知链。你必须让最终 notify 调用 /bin/zsh <当前用户的绝对主目录>/.local/bin/codex-notify-probe turn-ended。TOML 的数组参数不会展开 `~` 或 `${HOME}`，因此你必须写入实际绝对路径；如果 Codex 已经维护 --previous-notify 链，你必须在不截断该链的前提下接入该入口。你不得猜测或覆盖不相关的 config.toml 字段。

你必须重新加载 Hammerspoon，并且使用 ./scripts/doctor.sh、agent-alert-sound status 和 agent-notify "Codex" "安装测试" "这是一条测试提醒" 验证。你必须报告每条验证命令、退出码、实际检查结果和所有剩余风险。
```
