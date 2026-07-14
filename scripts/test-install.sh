#!/bin/zsh
# 这个隔离测试在临时主目录中运行安装器，并验证安装边界不会依赖真实用户配置。
set -euo pipefail

# 这个脚本路径用于计算仓库根目录与待测安装脚本。
script_directory="${0:A:h}"
# 这个仓库根目录提供固定的业务源码与安装入口。
repository_root="${script_directory:h}"
# 这个临时主目录隔离所有符号链接、Hammerspoon 指针和备份副作用。
temporary_home="$(mktemp -d)"

# 这个清理函数确保测试完成后不会留下临时机器状态。
cleanup_temporary_home() {
  rm -rf "$temporary_home"
}
trap cleanup_temporary_home EXIT

# 这个无配置场景验证安装器可以从空白新设备创建最小入口。
HOME="$temporary_home" "$repository_root/scripts/install.sh" >/dev/null
# 这个关联数组声明新设备必须且只能具备的四个公开入口及其仓库源码名称。
typeset -A expected_command_sources
expected_command_sources=(
  agent-notify agent-notify
  agent-alert-sound agent-alert-sound
  claude-agent-alert claude-agent-alert
  codex-notify-probe codex-notify-probe
)
for command_name source_file_name in ${(kv)expected_command_sources}; do
  # 这个符号链接路径是外部 AI 配置在临时主目录中调用的公开入口。
  command_link="$temporary_home/.local/bin/$command_name"
  # 这个期望源码路径确保入口只引用本仓库的业务实现，而不复制脚本。
  expected_command_source="$repository_root/bin/$source_file_name"
  [[ -L "$command_link" ]]
  [[ "${command_link:A}" == "${expected_command_source:A}" ]]
done
# 这个公开入口计数防止安装器意外恢复已废弃的第五个处理器链接。
public_entry_count="$(find "$temporary_home/.local/bin" -maxdepth 1 -type l | wc -l | tr -d ' ')"
[[ "$public_entry_count" == "4" ]]
[[ ! -e "$temporary_home/.local/bin/codex-notify-handler.py" && ! -L "$temporary_home/.local/bin/codex-notify-handler.py" ]]
/usr/bin/grep -Fq -- 'dofile(os.getenv("HOME")' "$temporary_home/.hammerspoon/init.lua"

# 这个历史链接模拟旧版安装结果，并验证安装器只会移除指向本仓库旧处理器的链接。
legacy_handler_link="$temporary_home/.local/bin/codex-notify-handler.py"
# 这个旧处理器源码路径用于限定安装器可以安全清理的历史链接目标。
legacy_handler_source="$repository_root/bin/codex-notify-handler.py"
ln -s "$legacy_handler_source" "$legacy_handler_link"
HOME="$temporary_home" "$repository_root/scripts/install.sh" >/dev/null
[[ ! -e "$legacy_handler_link" && ! -L "$legacy_handler_link" ]]

# 这个非仓库目标文件模拟用户自行保留的同名入口，安装器不得删除它。
foreign_handler_source="$temporary_home/user-managed-handler.py"
print -r -- '#!/bin/zsh' > "$foreign_handler_source"
ln -s "$foreign_handler_source" "$legacy_handler_link"
HOME="$temporary_home" "$repository_root/scripts/install.sh" >/dev/null
[[ -L "$legacy_handler_link" ]]
[[ "${legacy_handler_link:A}" == "${foreign_handler_source:A}" ]]
rm "$legacy_handler_link"

# 这个用户配置场景验证安装器追加受控块前会完整备份且保留无关自动化文本。
user_init_file="$temporary_home/.hammerspoon/init.lua"
print -r -- 'print("用户自动化必须保留")' > "$user_init_file"
HOME="$temporary_home" "$repository_root/scripts/install.sh" >/dev/null
/usr/bin/grep -Fq -- '用户自动化必须保留' "$user_init_file"
/usr/bin/grep -Fq -- '-- >>> agent-alert-notify loader >>>' "$user_init_file"
backup_count="$(find "$temporary_home/.local/state/agent-alert-notify/backups" -name hammerspoon-init.lua -type f | wc -l | tr -d ' ')"
[[ "$backup_count" -ge 1 ]]

# 这些损坏块覆盖缺失、倒置和重复标记，安装器必须在创建外部链接前拒绝它们。
corrupt_blocks=(
  '-- >>> agent-alert-notify loader >>>'
  '-- <<< agent-alert-notify loader <<<'
  $'-- <<< agent-alert-notify loader <<<\n-- >>> agent-alert-notify loader >>>'
  $'-- >>> agent-alert-notify loader >>>\n-- >>> agent-alert-notify loader >>>\n-- <<< agent-alert-notify loader <<<'
  $'-- >>> agent-alert-notify loader >>>\n-- <<< agent-alert-notify loader <<<\n-- <<< agent-alert-notify loader <<<'
)
for corrupt_block in "${corrupt_blocks[@]}"; do
  # 这个损坏主目录隔离每一种非法标记组合的外部副作用。
  corrupt_home="$(mktemp -d)"
  mkdir -p "$corrupt_home/.hammerspoon"
  print -r -- "$corrupt_block" > "$corrupt_home/.hammerspoon/init.lua"
  if HOME="$corrupt_home" "$repository_root/scripts/install.sh" >/dev/null 2>&1; then
    print -r -- '安装隔离测试失败：损坏加载块不应安装成功。'
    exit 1
  fi
  [[ ! -e "$corrupt_home/.local/bin/agent-notify" ]]
  rm -rf "$corrupt_home"
done

print -r -- '安装器隔离场景检查已经全部通过。'
