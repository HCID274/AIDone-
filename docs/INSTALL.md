# 安装与迁移说明

## 设计边界

这个仓库保存全部可维护逻辑。以下外部文件仍然不可避免，因为 Claude Code、Codex 与 Hammerspoon 都只会从固定位置读取入口配置：

| 外部位置 | 保留内容 | 是否保存业务逻辑 |
| --- | --- | --- |
| `~/.local/bin/agent-notify` 等四个命令 | 指向本仓库 `bin/` 的符号链接 | 否 |
| `~/.hammerspoon/init.lua` | 一行 `dofile` 加载指针 | 否 |
| `~/.claude/settings.json` | 两条 hook 命令地址 | 否 |
| `~/.codex/config.toml` | 一条 notify 命令地址 | 否 |

安装脚本不会复制任何完整业务脚本到上述位置。安装脚本会在改动既有文件前创建带时间戳的备份。

## 首次安装

```bash
git clone <你的 GitHub 仓库地址> ~/Documents/agent-alert-notify
cd ~/Documents/agent-alert-notify
./scripts/setup-python.sh
./scripts/test.sh
./scripts/install.sh
```

`setup-python.sh` 会由 `uv` 在用户级托管目录安装 CPython 3.10，并且只在仓库内创建 `.venv`。该脚本不会替换 macOS 的 `/usr/bin/python3`。`install.sh` 会建立四个命令符号链接，并且会为 Hammerspoon 写入一个最小加载器。脚本不会擅自改写 Claude Code 或 Codex 的配置，因为这两份配置可能包含用户自己的 hooks、通知链或认证设置。

随后，请使用 [`../prompts/NEW_MAC_SETUP.md`](../prompts/NEW_MAC_SETUP.md) 让 AI 在读取现有配置后合并两项配置。Claude Code 需要把 `Stop` 与 `Notification` hook 指向 `~/.local/bin/claude-agent-alert`。Codex 的 `notify` 数组必须把 `/bin/zsh` 和 `/Users/<实际用户名>/.local/bin/codex-notify-probe` 作为独立参数传入，并且必须保留已经存在的通知链；TOML 数组不会展开 `~` 或 `${HOME}`。

## 升级与同步

当你拉取仓库的新版本或修改本仓库代码后，请运行：

```bash
./scripts/test.sh
./scripts/install.sh
```

符号链接总是指向当前克隆目录，因此你不需要再次复制脚本。Hammerspoon 配置发生变化后，请执行：

```bash
hs -c 'hs.reload()'
```

## 提示声

```bash
agent-alert-sound on
agent-alert-sound off
agent-alert-sound toggle
agent-alert-sound status
agent-alert-sound test
agent-alert-sound sound Ping
```

提示声开关与自定义音效保存在 `~/.local/state/agent-alert/`，因为它们属于机器运行状态，不应提交到 Git。

## 回滚

安装脚本将备份写入 `~/.local/state/agent-alert-notify/backups/`。你可以恢复对应备份，或者删除以下最小引用以停止提醒：

```bash
rm ~/.local/bin/agent-notify
rm ~/.local/bin/agent-alert-sound
rm ~/.local/bin/claude-agent-alert
rm ~/.local/bin/codex-notify-probe
```

你也可以从 `~/.hammerspoon/init.lua` 删除标有 `agent-alert-notify` 的两行加载器。删除符号链接不会删除仓库中的源代码。
