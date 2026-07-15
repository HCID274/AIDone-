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

# 这个状态库链路测试验证两种线程字段都会查询来源，并且子 Agent 被抑制、主任务继续放行。
"$python3_binary" - "$repository_root/bin/codex-notify-handler.py" <<'PYTHON'
import importlib.util
import sqlite3
import sys
import tempfile
from pathlib import Path

# 这个处理器路径指向需要在隔离测试中导入的 Codex 通知模块。
handler_path = Path(sys.argv[1])
# 这个模块规格允许测试从源码路径加载处理器，而不修改用户的真实通知状态。
handler_specification = importlib.util.spec_from_file_location("codex_notify_handler", handler_path)
# 这个处理器模块承载需要验证的线程字段解析与子 Agent 判断函数。
handler_module = importlib.util.module_from_spec(handler_specification)
# 这个标志避免隔离导入时在仓库写入 Python 字节码文件。
sys.dont_write_bytecode = True
handler_specification.loader.exec_module(handler_module)

# 这个临时目录隔离模拟的 Codex 状态库，并在测试结束后自动删除。
with tempfile.TemporaryDirectory(prefix="agent-alert-test-") as temporary_directory:
    # 这个数据库路径替代真实状态库，避免测试读取或改动用户的 Codex 数据。
    database_path = Path(temporary_directory) / "state.sqlite"
    # 这个 SQLite 连接创建过滤逻辑实际查询的最小 threads 表。
    database_connection = sqlite3.connect(database_path)
    try:
        # 这个 WAL 设置覆盖处理器连接到 Codex 活动状态库时的读取模式。
        database_connection.execute("PRAGMA journal_mode=WAL")
        database_connection.execute("CREATE TABLE threads (id TEXT PRIMARY KEY, thread_source TEXT)")
        database_connection.executemany(
            "INSERT INTO threads (id, thread_source) VALUES (?, ?)",
            [("child-thread", "subagent"), ("main-thread", "user")],
        )
        database_connection.commit()
    finally:
        database_connection.close()
    # 这个替换路径让处理器的真实查询流程使用隔离状态库。
    handler_module.STATE_DB_PATH = database_path
    # 这个记忆数据库路径替代真实记忆作业库，避免测试读取或改动用户的记忆状态。
    memory_database_path = Path(temporary_directory) / "memories.sqlite"
    # 这个记忆数据库连接创建后台 worker 时间关联判断实际查询的最小 jobs 表。
    memory_database_connection = sqlite3.connect(memory_database_path)
    try:
        # 这个 WAL 设置覆盖处理器连接到 Codex 活动记忆库时的读取模式。
        memory_database_connection.execute("PRAGMA journal_mode=WAL")
        memory_database_connection.execute(
            "CREATE TABLE jobs (kind TEXT, job_key TEXT, status TEXT, worker_id TEXT, started_at INTEGER, finished_at INTEGER)"
        )
        # 这个固定时刻让短窗口边界断言不依赖测试运行速度。
        notification_timestamp = 1_700_000_000
        # 这些作业覆盖刚结束、窗口边界、运行中、历史恢复与非 memory_ 前缀的 worker。
        memory_database_connection.executemany(
            "INSERT INTO jobs (kind, job_key, status, worker_id, started_at, finished_at) VALUES (?, ?, ?, ?, ?, ?)",
            [
                ("memory_stage1", "main-thread", "done", "memory-worker", notification_timestamp - 2, notification_timestamp - 1),
                ("memory_stage1", "boundary-thread", "done", "boundary-memory-worker", notification_timestamp - 40, notification_timestamp - 30),
                ("memory_stage1", "running-thread", "running", "running-memory-worker", None, None),
                ("memory_stage1", "older-thread", "done", "expired-memory-worker", notification_timestamp - 40, notification_timestamp - 31),
                ("memoryXstage1", "non-memory-thread", "done", "non-memory-worker", notification_timestamp - 2, notification_timestamp - 1),
            ],
        )
        memory_database_connection.commit()
    finally:
        memory_database_connection.close()
    # 这个替换路径让处理器的后台记忆 worker 时间关联查询使用隔离作业库。
    handler_module.MEMORY_DB_PATH = memory_database_path
    # 这个连字符字段覆盖 Codex CLI 的子 Agent 通知格式。
    assert handler_module.is_subagent_turn({"thread-id": "child-thread"})
    # 这个下划线字段覆盖 Codex Desktop 的子 Agent 通知格式。
    assert handler_module.is_subagent_turn({"thread_id": "child-thread"})
    # 这个连字符主任务字段验证 Codex CLI 的 user 线程不会被子 Agent 过滤器误伤。
    assert not handler_module.is_subagent_turn({"thread-id": "main-thread"})
    # 这个下划线主任务字段验证 Codex Desktop 的 user 线程不会被子 Agent 过滤器误伤。
    assert not handler_module.is_subagent_turn({"thread_id": "main-thread"})
    # 这个空事件验证缺失线程标识时维持既有的安全放行行为。
    assert not handler_module.is_subagent_turn({})
    # 这个断言验证刚刚结束的记忆作业会抑制内部通知。
    assert handler_module.is_recent_memory_worker_turn({"thread_id": "memory-worker"}, notification_timestamp)
    # 这个断言验证窗口边界的完成作业仍然被识别为内部通知。
    assert handler_module.is_recent_memory_worker_turn({"thread_id": "boundary-memory-worker"}, notification_timestamp)
    # 这个断言验证缺失 started_at 的运行中作业仍然会抑制内部通知。
    assert handler_module.is_recent_memory_worker_turn({"thread_id": "running-memory-worker"}, notification_timestamp)
    # 这个断言验证历史记忆作业不会永久屏蔽同一 worker 线程后续的真实主任务通知。
    assert not handler_module.is_recent_memory_worker_turn({"thread_id": "expired-memory-worker"}, notification_timestamp)
    # 这个断言验证相似但不以 memory_ 开头的作业不会误伤用户主任务提醒。
    assert not handler_module.is_recent_memory_worker_turn({"thread_id": "non-memory-worker"}, notification_timestamp)
    # 这个断言验证被整理的主任务 job_key 不会被误判成后台 worker。
    assert not handler_module.is_recent_memory_worker_turn({"thread_id": "main-thread"}, notification_timestamp)
    # 这个原始通知函数在模拟后必须恢复，避免隔离测试泄漏进程级副作用。
    original_subprocess_run = handler_module.subprocess.run
    # 这个原始去抖函数在模拟后必须恢复，以避免文件时间戳干扰确定性断言。
    original_duplicate_check = handler_module.should_suppress_duplicate
    # 这个原始命令行参数列表在模拟 main 入口后必须恢复。
    original_argv = sys.argv
    # 这个命令记录列表收集主任务实际请求的提醒调用参数。
    notification_calls = []
    try:
        # 这个记录函数替代外部提醒命令，并只保存调用参数供断言使用。
        # 这个 arguments 参数保存 subprocess.run 收到的命令参数列表。
        # 这个 _keyword_arguments 参数接收 subprocess.run 的执行选项，但测试不需要读取它们。
        def record_notification_call(arguments: object, **_keyword_arguments: object) -> None:
            notification_calls.append(arguments)

        handler_module.subprocess.run = record_notification_call
        # 这个 client_name 参数表示当前通知客户端；测试固定关闭去抖以确保调用次数可预测。
        def never_suppress_duplicate(client_name: str) -> bool:
            return False

        handler_module.should_suppress_duplicate = never_suppress_duplicate
        # 这个原始时间函数用于在入口测试中固定记忆作业与通知事件的时间关系。
        original_time = handler_module.time.time
        # 这个固定时间与隔离记忆作业的 finished_at 保持在短窗口内。
        handler_module.time.time = lambda: notification_timestamp
        # 这组参数模拟 Codex Desktop 向处理器传入主任务完成事件。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread_id":"main-thread","client":"test","input-messages":["主任务"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证主任务通过过滤后实际调用统一提醒入口。
        assert len(notification_calls) == 1
        # 这组参数模拟 Codex CLI 向处理器传入主任务完成事件。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread-id":"main-thread","client":"test","input-messages":["主任务"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证 Codex CLI 的主任务字段同样会实际调用统一提醒入口。
        assert len(notification_calls) == 2
        # 这组参数模拟 Codex Desktop 向处理器传入子 Agent 完成事件。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread_id":"child-thread","client":"test","input-messages":["子任务"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证子 Agent 被过滤后不会额外调用统一提醒入口。
        assert len(notification_calls) == 2
        # 这组参数模拟 Codex CLI 向处理器传入子 Agent 完成事件。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread-id":"child-thread","client":"test","input-messages":["子任务"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证 Codex CLI 的子 Agent 字段同样不会额外调用统一提醒入口。
        assert len(notification_calls) == 2
        # 这组参数模拟 Codex Desktop 向处理器传入后台记忆 worker 完成事件。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread_id":"memory-worker","client":"test","input-messages":["记忆整理"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证后台记忆 worker 不会额外调用统一提醒入口。
        assert len(notification_calls) == 2
        # 这组参数模拟仍在运行的后台记忆 worker 完成事件。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread_id":"running-memory-worker","client":"test","input-messages":["记忆整理"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证运行中的后台记忆 worker 同样不会额外调用统一提醒入口。
        assert len(notification_calls) == 2
        # 这组参数模拟曾经执行过记忆作业、但已经超过关联窗口的线程完成真实主任务。
        sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread_id":"expired-memory-worker","client":"test","input-messages":["恢复后的主任务"],"last-assistant-message":"完成"}']
        handler_module.main()
        # 这个断言验证后台记忆 worker 不会成为永久黑名单，恢复后的真实主任务仍会弹窗。
        assert len(notification_calls) == 3
        # 这组参数模拟状态数据库与记忆数据库均暂不可读时的 Codex Desktop 主任务完成事件。
        unavailable_database_path = Path(temporary_directory) / "unavailable.sqlite"
        # 这两个原始路径用于在降级测试后恢复隔离数据库配置。
        original_state_database_path = handler_module.STATE_DB_PATH
        original_memory_database_path = handler_module.MEMORY_DB_PATH
        try:
            handler_module.STATE_DB_PATH = unavailable_database_path
            handler_module.MEMORY_DB_PATH = unavailable_database_path
            sys.argv = ["codex-notify-handler.py", "turn-ended", '{"thread_id":"main-thread","client":"test","input-messages":["主任务"],"last-assistant-message":"完成"}']
            handler_module.main()
            # 这个断言验证状态库不可读时主任务仍会调用统一提醒入口。
            assert len(notification_calls) == 4
        finally:
            handler_module.STATE_DB_PATH = original_state_database_path
            handler_module.MEMORY_DB_PATH = original_memory_database_path
    finally:
        handler_module.subprocess.run = original_subprocess_run
        handler_module.should_suppress_duplicate = original_duplicate_check
        handler_module.time.time = original_time
        sys.argv = original_argv
PYTHON

# 这个安装隔离测试验证外部薄入口、已有配置保留、损坏标记拒绝与备份行为。
"$repository_root/scripts/test-install.sh"

# 这些必需文件共同保证新设备可以根据提示词完成安装与配置。
for required_file in "$repository_root/hammerspoon/agent-alert-notify.lua" "$repository_root/docs/INSTALL.md" "$repository_root/prompts/NEW_MAC_SETUP.md" "$repository_root/config-examples/claude-hooks.json" "$repository_root/config-examples/codex-notify.toml"; do
  [[ -f "$required_file" ]]
done

print -r -- "仓库脚本语法与必需文件检查已经全部通过。"
