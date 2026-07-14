#!/bin/zsh
# 这个轻量测试脚本验证仓库内脚本可解析，并且验证核心文件与配置示例都存在。
set -euo pipefail

# 这个脚本路径用于计算仓库根目录。
script_directory="${0:A:h}"
# 这个仓库根目录包含本轮需要验证的全部源码。
repository_root="${script_directory:h}"
# 这个环境初始化脚本必须能够在首次执行和重复执行时都稳定创建 uv Python 3.10 环境。
python_setup_script="$repository_root/scripts/setup-python.sh"
[[ -x "$python_setup_script" ]] || { print -r -- "测试失败：环境初始化脚本不可执行。"; exit 1; }
# 这个环境守卫必须拒绝系统 Python，并只返回 uv 托管的仓库解释器。
managed_python_guard="$repository_root/scripts/require-managed-python.sh"
[[ -x "$managed_python_guard" ]] || { print -r -- "测试失败：Python 环境守卫不可执行。"; exit 1; }
# 这两次调用覆盖首次创建和重复执行；初始化脚本每次均会清除错误版本或非 uv 环境。
"$python_setup_script" >/dev/null
"$python_setup_script" >/dev/null
# 这个环境变量模拟外部配置试图禁用受管理解释器；脚本的显式选项仍必须保持 uv 来源。
UV_NO_MANAGED_PYTHON=1 "$python_setup_script" >/dev/null
# 这个 Python 解释器由守卫返回，用于内存编译 Python 源码。
python3_binary="$("$managed_python_guard")"
# 这个版本断言保证 test 不会在错误解释器上得到伪通过。
"$python3_binary" -c 'import sys; raise SystemExit(0 if sys.version_info[:2] == (3, 10) else 1)'

# 这些 zsh 脚本必须通过语法检查，才能成为 Claude Code、Codex 或用户 shell 的入口。
for shell_script in "$repository_root/bin/agent-alert-sound" "$repository_root/bin/agent-notify" "$repository_root/bin/claude-agent-alert" "$repository_root/bin/codex-notify-probe" "$repository_root/scripts/install.sh" "$repository_root/scripts/doctor.sh" "$repository_root/scripts/require-managed-python.sh" "$repository_root/scripts/setup-python.sh"; do
  /bin/zsh -n "$shell_script"
done

# 这些 Python 文件通过内存编译验证语法，且不会在仓库写入 __pycache__ 文件。
for python_script in "$repository_root/bin/claude-agent-alert.py" "$repository_root/bin/codex-notify-handler.py"; do
  "$python3_binary" -c 'import pathlib,sys; compile(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), sys.argv[1], "exec")' "$python_script"
done

# 这个导入测试执行模块顶层类型标注，避免未导入的类型名称在 hook 启动时才崩溃。
for python_module in "$repository_root/bin/claude-agent-alert.py" "$repository_root/bin/codex-notify-handler.py"; do
  "$python3_binary" -c 'import importlib.util,sys; sys.dont_write_bytecode=True; specification=importlib.util.spec_from_file_location("agent_alert_test", sys.argv[1]); module=importlib.util.module_from_spec(specification); specification.loader.exec_module(module)' "$python_module"
done

# 这个安装隔离测试验证外部薄入口、已有配置保留、损坏标记拒绝与备份行为。
"$repository_root/scripts/test-install.sh"

# 这些必需文件共同保证新设备可以根据提示词完成安装与配置。
for required_file in "$repository_root/hammerspoon/agent-alert-notify.lua" "$repository_root/docs/INSTALL.md" "$repository_root/prompts/NEW_MAC_SETUP.md" "$repository_root/config-examples/claude-hooks.json" "$repository_root/config-examples/codex-notify.toml"; do
  [[ -f "$required_file" ]]
done

print -r -- "仓库脚本语法与必需文件检查已经全部通过。"
