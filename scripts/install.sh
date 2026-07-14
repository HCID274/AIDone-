#!/bin/zsh
# 这个安装脚本把外部依赖压缩为符号链接和 Hammerspoon 最小加载器；完整逻辑始终留在仓库。
set -euo pipefail

# 这个脚本路径用于在任意克隆目录中定位仓库根目录。
script_directory="${0:A:h}"
# 这个仓库根目录是所有业务源码的唯一位置。
repository_root="${script_directory:h}"
# 这个备份时间戳用于在覆盖旧入口前保留可恢复副本。
backup_timestamp="$(date +%Y%m%d-%H%M%S)"
# 这个备份目录仅保存被替换的外部薄入口，不保存仓库业务代码。
backup_directory="$HOME/.local/state/agent-alert-notify/backups/$backup_timestamp"
# 这个命令目录是 Claude Code 和 Codex 配置所要求的稳定入口位置。
command_directory="$HOME/.local/bin"
# 这个 Hammerspoon 目录包含用户机器上唯一不可避免的初始化指针。
hammerspoon_directory="$HOME/.hammerspoon"
# 这个配置目录保存包含本机绝对仓库路径的 Hammerspoon 两行加载器。
loader_directory="$HOME/.config/agent-alert-notify"
# 这个加载器文件不包含卡片逻辑，只包含对仓库 Lua 源码的 dofile 调用。
loader_file="$loader_directory/hammerspoon-loader.lua"
# 这个 Hammerspoon 初始化文件可能同时包含用户其他自动化配置。
hammerspoon_init_file="$hammerspoon_directory/init.lua"

# 这个 Python 解释器由统一守卫验证版本与 uv 来源，然后生成 Lua 安全字符串并更新受控块。
python3_binary="$("$repository_root/scripts/require-managed-python.sh")"

# 这个标记块允许安装脚本在保留用户其他 Hammerspoon 自动化的前提下幂等更新加载入口。
loader_start_marker='-- >>> agent-alert-notify loader >>>'
loader_end_marker='-- <<< agent-alert-notify loader <<<'
loader_block="${loader_start_marker}"$'\n''dofile(os.getenv("HOME") .. "/.config/agent-alert-notify/hammerspoon-loader.lua")'$'\n'"${loader_end_marker}"
# 这个标志记录安装前是否已有 Hammerspoon 初始化文件，避免首次安装时重复追加加载块。
hammerspoon_init_existed=0
[[ -f "$hammerspoon_init_file" ]] && hammerspoon_init_existed=1

# 这个加载块状态仅允许 absent 或 present；任何重复、倒置或缺失一端的标记都会被拒绝。
loader_block_state="$("$python3_binary" - "$hammerspoon_init_file" "$loader_start_marker" "$loader_end_marker" <<'PYTHON'
import sys
from pathlib import Path

# 这个初始化文件可能不存在，也可能含有用户自己的 Hammerspoon 自动化。
init_file = Path(sys.argv[1])
# 这两个标记界定安装器唯一可以更新的加载块。
start_marker, end_marker = sys.argv[2], sys.argv[3]
if not init_file.exists():
    print("absent")
else:
    # 这个原始文本用于精确检查两个标记的次数和相对顺序。
    init_content = init_file.read_text(encoding="utf-8")
    start_count = init_content.count(start_marker)
    end_count = init_content.count(end_marker)
    if start_count == 0 and end_count == 0:
        print("absent")
    elif start_count == 1 and end_count == 1 and init_content.index(start_marker) < init_content.index(end_marker):
        print("present")
    else:
        print("invalid")
PYTHON
)"
if [[ "$loader_block_state" == "invalid" ]]; then
  print -r -- "安装失败：Hammerspoon 加载块不完整；安装器没有修改任何入口。"
  exit 1
fi

# 这个数组列出需要暴露给外部工具的稳定命令名与仓库源码文件名。
typeset -A command_sources
command_sources=(
  agent-notify agent-notify
  agent-alert-sound agent-alert-sound
  claude-agent-alert claude-agent-alert
  codex-notify-probe codex-notify-probe
)

# 这个预检在任何外部写入前确认每个符号链接目标都是可执行源码。
for command_name source_file_name in ${(kv)command_sources}; do
  source_file="$repository_root/bin/$source_file_name"
  [[ -x "$source_file" ]] || { print -r -- "安装失败：仓库源文件不可执行：$source_file"; exit 1; }
done

mkdir -p "$command_directory" "$hammerspoon_directory" "$loader_directory" "$backup_directory"

# 这个 Lua 字符串安全编码仓库绝对路径，以支持路径中的空格和非 ASCII 字符。
lua_source_path="$("$python3_binary" -c 'import json,sys; print(json.dumps(sys.argv[1], ensure_ascii=False))' "$repository_root/hammerspoon/agent-alert-notify.lua")"
# 这个现有加载器在更新前会被备份，以便用户回滚到安装前状态。
[[ -f "$loader_file" ]] && cp "$loader_file" "$backup_directory/hammerspoon-loader.lua"
printf '%s\n' '-- 此文件由 Agent Alert Notify 安装脚本生成；完整逻辑位于 Git 仓库。' "dofile($lua_source_path)" > "$loader_file"

if [[ "$hammerspoon_init_existed" == "0" ]]; then
  print -r -- "$loader_block" > "$hammerspoon_init_file"
else
  # 这个备份在修改既有 Hammerspoon 初始化文件前保存完整原文，便于可靠回滚。
  cp "$hammerspoon_init_file" "$backup_directory/hammerspoon-init.lua"
  if [[ "$loader_block_state" == "present" ]]; then
    # 这个 Python 小修改只替换受控标记之间的内容，不触碰用户其余 Hammerspoon 配置。
    "$python3_binary" - "$hammerspoon_init_file" "$loader_block" <<'PYTHON'
import sys
from pathlib import Path

# 这个目标文件是用户现有的 Hammerspoon 初始化配置。
target_file = Path(sys.argv[1])
# 这个受控块是安装器唯一有权限更新的加载器文本。
replacement_block = sys.argv[2]
# 这个原始内容可能含有用户维护的其他自动化代码。
original_content = target_file.read_text(encoding="utf-8")
# 这个起始标记定位安装器拥有的块范围。
start_marker = "-- >>> agent-alert-notify loader >>>"
# 这个结束标记定位安装器拥有的块范围。
end_marker = "-- <<< agent-alert-notify loader <<<"
# 这个起始位置必须存在，因为 shell 已经完成存在性检查。
start_index = original_content.index(start_marker)
# 这个结束位置包含完整结束标记，使替换不会残留旧指针。
end_index = original_content.index(end_marker, start_index) + len(end_marker)
target_file.write_text(
    original_content[:start_index] + replacement_block + original_content[end_index:],
    encoding="utf-8",
)
PYTHON
  else
    # 这个分支在用户已有 Hammerspoon 配置末尾追加受控加载块，而不覆盖其自动化代码。
    printf '\n%s\n' "$loader_block" >> "$hammerspoon_init_file"
  fi
fi

# 这个循环只建立指向仓库源码的符号链接，从而避免外部目录出现业务代码副本。
for command_name source_file_name in ${(kv)command_sources}; do
  # 这个源文件是仓库内唯一可编辑的可执行文件。
  source_file="$repository_root/bin/$source_file_name"
  # 这个外部路径是对应 AI 工具或用户 shell 调用的稳定命令名。
  command_link="$command_directory/$command_name"
  if [[ -L "$command_link" && "${command_link:A}" == "${source_file:A}" ]]; then
    continue
  fi
  if [[ -e "$command_link" || -L "$command_link" ]]; then
    mv "$command_link" "$backup_directory/$command_name"
  fi
  ln -s "$source_file" "$command_link"
done

# 这个历史链接不再是公开入口；探针会直接以 uv Python 调用仓库处理器，因此安全移除本安装器旧版本创建的链接。
legacy_handler_link="$command_directory/codex-notify-handler.py"
legacy_handler_source="$repository_root/bin/codex-notify-handler.py"
if [[ -L "$legacy_handler_link" && "${legacy_handler_link:A}" == "${legacy_handler_source:A}" ]]; then
  rm "$legacy_handler_link"
fi

print -r -- "安装脚本已经把业务源码集中保留在：$repository_root"
print -r -- "安装脚本已经建立四个外部符号链接和一个 Hammerspoon 加载指针。"
print -r -- "安装脚本没有修改 ~/.claude/settings.json 或 ~/.codex/config.toml。"
print -r -- "请按照 prompts/NEW_MAC_SETUP.md 合并 Claude Code 与 Codex 配置。"
