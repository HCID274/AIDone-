# 新 Mac 一键部署 · AI 执行手册

> **这份文档是给 AI 执行代理（Codex 或 Claude Code）读的作战手册。**
> 目标：在一台新 Mac 上，把 Claude Code 和 Codex 的「完成提醒」快速绑定好——它们每完成一轮对话，就通过 Hammerspoon 在屏幕顶部弹出一张可点击的提醒卡片。

## 人类使用方法（30 秒）

在新 Mac 上只做三步，剩下交给 AI：

```bash
git clone git@github.com:HCID274/AIDone-.git ~/Documents/agent-alert-notify
cd ~/Documents/agent-alert-notify
# 然后把本文件（prompts/NEW_MAC_SETUP.md）整篇发给 Codex 或 Claude Code，说“按这个手册部署”
```

---

## 给执行 AI 的总原则（必须逐条遵守）

1. **仓库根 = 当前工作目录**，所有业务代码只留在这里；外部位置只放符号链接和最小配置指针。
2. **改仓库外的文件前**（`~/.claude/`、`~/.codex/`、`~/.hammerspoon/`），先读现状 → 汇报你要改什么和为什么 → 确认已有带时间戳备份，再动手。
3. **绝不整体覆盖** `settings.json` 或 `config.toml`；只做最小合并，保留用户已有的字段、hooks、通知链、认证信息。
4. **不替换系统 `/usr/bin/python3`**；本项目的 Python 由 `uv` 管理在仓库 `.venv` 里。
5. **每步跑完贴出命令、退出码、关键输出**；某步失败就先诊断再继续，不许跳步、不许空口说完成。

---

## 阶段 0 · 前置依赖

先检查，缺什么装什么：

```bash
command -v brew hs uv; ls -d /Applications/Hammerspoon.app 2>/dev/null
```

| 依赖 | 安装方式 | 备注 |
| --- | --- | --- |
| Homebrew | 见 brew.sh | 包管理器 |
| Hammerspoon | `brew install --cask hammerspoon` | 装完**手动启动一次**，在系统设置授予「辅助功能」权限（渲染卡片需要） |
| uv | `brew install uv` | 用来装受管理的 Python 3.10 |
| Claude Code / Codex | 见各自官网 | 通常已装——你正运行在其中之一 |

确认 Hammerspoon 已在运行后再往下走。

---

## 阶段 1 · 定位仓库 + 取绝对主目录

```bash
ls scripts/install.sh bin/ hammerspoon/    # 确认在仓库根
echo "$HOME"                                 # 记下这个绝对路径，阶段 6 要用
```

---

## 阶段 2 · Python 环境

```bash
./scripts/setup-python.sh
```

**期望**：末尾打印 `Python 3.10.x`。脚本用 uv 安装 3.10 并在仓库 `.venv` 建环境，不碰系统 Python。失败就按提示排查 uv，不要继续。

---

## 阶段 3 · 自检（语法 + 兼容 + 必需文件）

```bash
./scripts/test.sh
```

**期望**：输出两行「全部通过」。这步验证脚本语法、Python 3.9 注解兼容、必需文件齐全。**失败禁止继续。**

---

## 阶段 4 · 建立链接（不碰 Claude/Codex 配置）

```bash
./scripts/install.sh
```

它只做两件事，都会先备份：
- 在 `~/.local/bin/` 建 **4 个符号链接**：`agent-notify`、`agent-alert-sound`、`claude-agent-alert`、`codex-notify-probe` → 仓库 `bin/` 同名薄壳。
- 写 Hammerspoon 最小加载器：`~/.config/agent-alert-notify/hammerspoon-loader.lua` + 在 `~/.hammerspoon/init.lua` 插入一个受控加载块（保留你已有的 Hammerspoon 配置）。

它**不会**改 `~/.claude/settings.json` 或 `~/.codex/config.toml`——那两项在阶段 5、6 手动最小合并。

---

## 阶段 5 · 合并 Claude Code 配置

文件：`~/.claude/settings.json`。先读现有内容并备份，再把下面两个 hook 合并进 `hooks`（**保留任何已有 hooks 和字段，不要覆盖整个文件**）：

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [ { "type": "command", "command": "${HOME}/.local/bin/claude-agent-alert" } ] }
    ],
    "Notification": [
      { "hooks": [ { "type": "command", "command": "${HOME}/.local/bin/claude-agent-alert" } ] }
    ]
  }
}
```

- Claude 的 hook command **支持 `${HOME}`**，直接用即可，无需写死绝对路径。
- 若已存在 `Stop` / `Notification` hooks，**追加**本条，不要删除对方的。
- **生效时机**：Claude Code 的 hooks 只在**新会话**加载——当前会话不会触发，部署后需新开一个会话验证。

---

## 阶段 6 · 合并 Codex 配置

文件：`~/.codex/config.toml`。先读现有 `notify` 并备份。目标是让 `notify` 最终调用本仓库入口：

```toml
notify = ["/bin/zsh", "<阶段1的 $HOME 绝对路径>/.local/bin/codex-notify-probe", "turn-ended"]
```

关键规则（踩错必坏）：
- **TOML 数组不展开 `~` 或 `${HOME}`**，必须写死真实绝对路径，例如 `/Users/yourname/.local/bin/codex-notify-probe`。用阶段 1 里 `echo $HOME` 的实际值替换。
- **若 Codex 已有 `notify`**（可能指向别的通知程序，或已有 `--previous-notify` 链）：**不要截断它**，把本入口接进去、保留原有链。Codex App 重启时会重写 `notify`，但会把已有入口收进 `--previous-notify` 参数继续调用——这是官方行为，你保留即可。
- **不要改动** `config.toml` 里任何其他字段（`model`、认证、`projects` 等）。

---

## 阶段 7 · 重载 Hammerspoon

```bash
hs -c 'hs.reload()'
```

若 `hs` CLI 不可用：打开 Hammerspoon → 菜单栏图标 → Reload Config。（IPC/CLI 由本仓库 loader 处理，正常无需手动配置。）

---

## 阶段 8 · 验收（三条硬证据，缺一不可）

```bash
./scripts/doctor.sh                                    # ① 全部“通过”
agent-alert-sound status                               # ② 打印提示声状态（默认 on）
agent-notify "Codex" "安装测试" "看到这张卡即部署成功"  # ③ 屏幕顶部弹出可点击卡片
```

- ① `doctor.sh` 五项全绿：uv Python 3.10 / 4 个符号链接 / Hammerspoon 加载器 / hs CLI。
- ③ 屏幕顶部应出现卡片并响一声（除非提示声已 `off`）；点卡片正文会关闭并跳转对应 App。

三条都满足 = 部署完成。之后：**Codex 任意对话完成即弹卡**；**Claude 需新开会话**后其完成才弹卡。

---

## 排障速查

| 症状 | 处理 |
| --- | --- |
| `doctor.sh` 某项失败 | Python 项→重跑 `setup-python.sh`；软链/loader 项→重跑 `install.sh` |
| doctor 全绿但不弹卡 | 确认 Hammerspoon 在运行且已 reload；查 `~/.local/state/agent-alert/error.log` |
| Codex 弹卡但 Claude 不弹 | 确认已**新开** Claude 会话；确认 `settings.json` 的 hooks 合并正确 |
| 一次对话里子 agent 完成也弹卡 | 正常不会——本系统已按 Codex `thread_source` 过滤子 agent；若仍出现请查 error.log |
| 提示声太吵 | `agent-alert-sound off` |

## 回滚

删除 4 个符号链接 + `~/.hammerspoon/init.lua` 里 `agent-alert-notify` 加载块即可停用。安装备份在 `~/.local/state/agent-alert-notify/backups/<时间戳>/`。
