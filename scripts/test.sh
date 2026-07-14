#!/bin/zsh
# 这个轻量测试脚本验证仓库内脚本可解析，并且验证核心文件与配置示例都存在。
set -euo pipefail

# 这个脚本路径用于计算仓库根目录。
script_directory="${0:A:h}"
# 这个仓库根目录包含本轮需要验证的全部源码。
repository_root="${script_directory:h}"
# 这个 Python 解释器用于内存编译 Python 源码，兼容系统 Python 与 Homebrew Python。
python3_binary="${PYTHON3_BIN:-$(command -v python3 2>/dev/null || true)}"
[[ -n "$python3_binary" ]]

# 这些 zsh 脚本必须通过语法检查，才能成为 Claude Code、Codex 或用户 shell 的入口。
for shell_script in "$repository_root/bin/agent-alert-sound" "$repository_root/bin/agent-notify" "$repository_root/bin/codex-notify-probe" "$repository_root/scripts/install.sh" "$repository_root/scripts/doctor.sh"; do
  /bin/zsh -n "$shell_script"
done

# 这些 Python 文件通过内存编译验证语法，且不会在仓库写入 __pycache__ 文件。
for python_script in "$repository_root/bin/claude-agent-alert.py" "$repository_root/bin/codex-notify-handler.py"; do
  "$python3_binary" -c 'import pathlib,sys; compile(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), sys.argv[1], "exec")' "$python_script"
done

# 这个安装隔离测试验证外部薄入口、已有配置保留、损坏标记拒绝与备份行为。
"$repository_root/scripts/test-install.sh"

# 这些必需文件共同保证新设备可以根据提示词完成安装与配置。
for required_file in "$repository_root/hammerspoon/agent-alert-notify.lua" "$repository_root/docs/INSTALL.md" "$repository_root/prompts/NEW_MAC_SETUP.md" "$repository_root/config-examples/claude-hooks.json" "$repository_root/config-examples/codex-notify.toml"; do
  [[ -f "$required_file" ]]
done

print -r -- "仓库脚本语法与必需文件检查已经全部通过。"
