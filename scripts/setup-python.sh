#!/bin/zsh
# 这个脚本使用 uv 安装仓库要求的 CPython 3.10，并在仓库内创建独立虚拟环境。
set -euo pipefail

# 这个脚本路径用于在任意克隆目录中定位仓库根目录。
script_directory="${0:A:h}"
# 这个仓库根目录承载项目专属的 Python 虚拟环境。
repository_root="${script_directory:h}"
# 这个 uv 命令必须存在，才能避免使用 macOS 系统自带 Python。
uv_binary="$(command -v uv 2>/dev/null || true)"
[[ -n "$uv_binary" ]] || { print -r -- "环境初始化失败：系统没有找到 uv。"; exit 1; }
# 这个虚拟环境路径是所有提醒脚本唯一允许使用的 Python 解释器位置。
virtual_environment_directory="$repository_root/.venv"
# 这个虚拟环境解释器必须由 uv 以 Python 3.10 创建。
virtual_environment_python="$virtual_environment_directory/bin/python"
# 这个 uv 安装目录提供本次创建后可精确比对的受管理基础解释器位置。
managed_python_directory="$("$uv_binary" python dir)"

# 这个命令将 CPython 3.10 安装到 uv 的用户级托管目录，而不会替换 /usr/bin/python3。
"$uv_binary" python install --managed-python 3.10
# 这个命令每次都由 uv 重建环境，因此非 uv 创建或错误版本的已有环境不能被误复用。
"$uv_binary" venv --clear --managed-python --python 3.10 "$virtual_environment_directory"
[[ -x "$virtual_environment_python" ]] || { print -r -- "环境初始化失败：uv 没有创建 .venv/bin/python。"; exit 1; }
# 这个来源校验拒绝受外部 uv 配置干扰后错误选中的系统 Python 3.10。
"$virtual_environment_python" - "$managed_python_directory" <<'PYTHON'
import sys
from pathlib import Path

# 这个 uv 目录是当前用户由 uv 管理的全部基础解释器根目录。
managed_directory = Path(sys.argv[1]).resolve()
# 这个基础解释器路径会在虚拟环境中指向实际创建环境的 CPython。
base_executable = Path(getattr(sys, "_base_executable", sys.executable)).resolve()
# 这个版本元组必须精确匹配项目支持的 Python 3.10。
required_version = (3, 10)
# 这个来源判断拒绝不位于当前 uv 托管目录中的系统或第三方解释器。
is_uv_managed = managed_directory == base_executable or managed_directory in base_executable.parents
raise SystemExit(0 if sys.version_info[:2] == required_version and is_uv_managed else 1)
PYTHON
# 这个版本输出提供新设备安装完成后的可审计证据。
"$virtual_environment_python" --version
