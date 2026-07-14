#!/bin/zsh
# 这个诊断脚本只读取当前机器的安装状态，并报告各外部薄入口是否仍然指向本仓库。
set -u

# 这个脚本路径用于计算仓库根目录。
script_directory="${0:A:h}"
# 这个仓库根目录应当与所有符号链接目标相匹配。
repository_root="${script_directory:h}"
# 这个累计状态在任一检查失败时变为非零。
exit_status=0
# 这个环境守卫统一验证 Python 3.10 版本与 uv 托管来源。
managed_python_guard="$repository_root/scripts/require-managed-python.sh"

# 这个函数打印通过或失败结果，并让诊断输出适合人工和 AI 读取。
check_result() {
  # 这个结果布尔值由调用方传入，1 代表通过。
  local passed="$1"
  # 这个说明文本描述当前检查的外部依赖。
  local description="$2"
  if [[ "$passed" == "1" ]]; then
    print -r -- "通过：$description"
  else
    print -r -- "失败：$description"
    exit_status=1
  fi
}

if [[ -x "$managed_python_guard" ]] && "$managed_python_guard" >/dev/null 2>&1; then
  check_result 1 "uv 虚拟环境使用 Python 3.10。"
else
  check_result 0 "uv 虚拟环境缺失或没有使用 Python 3.10。"
fi

# 这个关联数组保持外部命令名与仓库目标文件之间的一一对应关系。
typeset -A command_sources
command_sources=(
  agent-notify agent-notify
  agent-alert-sound agent-alert-sound
  claude-agent-alert claude-agent-alert
  codex-notify-probe codex-notify-probe
)
for command_name source_file_name in ${(kv)command_sources}; do
  # 这个链接路径是外部 AI 配置实际调用的命令位置。
  command_link="$HOME/.local/bin/$command_name"
  # 这个期望路径是 Git 仓库中的唯一源码位置。
  expected_source="$repository_root/bin/$source_file_name"
  if [[ -L "$command_link" && "${command_link:A}" == "${expected_source:A}" ]]; then
    check_result 1 "$command_link 指向仓库源码。"
  else
    check_result 0 "$command_link 没有指向 $expected_source。"
  fi
done

# 这个加载器应当只引用仓库的 Hammerspoon 源码，而不包含渲染逻辑副本。
loader_file="$HOME/.config/agent-alert-notify/hammerspoon-loader.lua"
if [[ -f "$loader_file" ]] && /usr/bin/grep -Fq -- "$repository_root/hammerspoon/agent-alert-notify.lua" "$loader_file"; then
  check_result 1 "Hammerspoon 加载器引用仓库 Lua 源码。"
else
  check_result 0 "Hammerspoon 加载器缺失或没有引用当前仓库。"
fi

if command -v hs >/dev/null 2>&1; then
  check_result 1 "Hammerspoon CLI 可用。"
else
  check_result 0 "Hammerspoon CLI 不在 PATH 中。"
fi

exit "$exit_status"
