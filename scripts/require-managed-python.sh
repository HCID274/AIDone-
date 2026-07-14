#!/bin/zsh
# 这个守卫脚本只返回由 uv 托管且版本严格为 Python 3.10 的仓库解释器路径。
set -euo pipefail

# 这个脚本路径用于从任意调用目录定位仓库根目录。
script_directory="${0:A:h}"
# 这个仓库根目录限定唯一允许执行的项目虚拟环境。
repository_root="${script_directory:h}"
# 这个项目解释器必须位于当前仓库的 .venv，而不能依赖调用者的 PATH。
virtual_environment_python="$repository_root/.venv/bin/python"
[[ -x "$virtual_environment_python" ]] || { print -r -- "Python 环境检查失败：请先运行 $repository_root/scripts/setup-python.sh。" >&2; exit 1; }

# 这个内嵌检查同时验证解释器版本与 uv 安装路径特征，避免错误版本或系统 Python 伪装成项目环境。
if ! "$virtual_environment_python" <<'PYTHON'
import sys
from pathlib import Path

# 这个基础解释器路径会在虚拟环境中指向实际创建环境的 CPython。
base_executable = Path(getattr(sys, "_base_executable", sys.executable)).resolve()
# 这个版本元组必须精确匹配项目支持的 Python 3.10。
required_version = (3, 10)
# 这个目录特征是 uv 默认受管理解释器的固定路径层级，并且不会受安装隔离测试的 HOME 覆盖影响。
is_uv_managed = "/uv/python/" in base_executable.as_posix()
raise SystemExit(0 if sys.version_info[:2] == required_version and is_uv_managed else 1)
PYTHON
then
  print -r -- "Python 环境检查失败：仓库 .venv 没有使用 uv 托管的 Python 3.10。请重新运行 $repository_root/scripts/setup-python.sh。" >&2
  exit 1
fi

print -r -- "$virtual_environment_python"
