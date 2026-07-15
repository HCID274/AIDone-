"""这个 Codex 事件处理器从 notify JSON 提取标题与最后回复，并生成顶部提醒卡片。"""

import json
import os
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

# 这个脚本目录始终解析到仓库源文件，不依赖用户克隆仓库时选择的绝对路径。
SCRIPT_DIRECTORY = Path(__file__).resolve().parent
# 这个统一入口负责与 Hammerspoon 通信和声音去重。
NOTIFY_COMMAND = SCRIPT_DIRECTORY / "agent-notify"
# 这个 session 索引保存 Codex App 生成后的真实线程标题。
SESSION_INDEX_PATH = Path.home() / ".codex" / "session_index.jsonl"
# 这个运行状态目录保存各客户端的最近提醒时间戳。
STATE_DIRECTORY = Path.home() / ".local" / "state" / "agent-alert"
# 这个状态库由当前 Codex Desktop 写入，其 threads 表用 thread_source 区分主对话与子 agent 线程。
STATE_DB_PATH = Path.home() / ".codex" / "state_5.sqlite"
# 这个记忆作业库记录后台 memory_* 作业实际使用的 worker_id 线程。
MEMORY_DB_PATH = Path.home() / ".codex" / "memories_1.sqlite"
# 这个短窗口仅覆盖记忆作业结束后立即送达的内部通知，避免把同一线程后续真正的主回复永久屏蔽。
MEMORY_NOTIFICATION_WINDOW_SECONDS = 30


def truncate_text(raw_text: str | None, limit: int) -> str:
    """这个函数压缩空白并把文本限制在卡片可读长度内。"""
    # 这个标准化文本兼容空值，且避免换行破坏单行标题。
    normalized_text = " ".join((raw_text or "").split())
    return normalized_text[:limit] + ("…" if len(normalized_text) > limit else "")


def lookup_thread_title(event: dict[str, object]) -> str | None:
    """这个函数按 thread-id 从 Codex 索引检索最后一次记录的真实 UI 标题。"""
    if event.get("client") == "codex_exec":
        return None
    # 这个线程标识连接 notify 事件与 session 索引记录。
    thread_id = extract_thread_id(event)
    if not thread_id:
        return None
    # 这个候选标题会随着索引中的重命名历史不断更新。
    latest_title: str | None = None
    try:
        with SESSION_INDEX_PATH.open(encoding="utf-8") as index_file:
            for index_line in index_file:
                if thread_id not in index_line:
                    continue
                try:
                    index_record = json.loads(index_line)
                except json.JSONDecodeError:
                    continue
                if index_record.get("id") == thread_id:
                    latest_title = index_record.get("thread_name") or latest_title
    except OSError:
        pass
    return latest_title


def is_title_generation_turn(first_input: str) -> bool:
    """这个函数识别 Codex 内部生成 UI 标题的后台回合，避免它重复弹出卡片。"""
    return "Generate a concise UI title" in first_input


def update_generated_title(event: dict[str, object]) -> None:
    """这个函数提取后台标题回合结果，并更新最近一张 Codex 卡片的标题行。"""
    try:
        # 这个 JSON 字符串由标题生成器写入 last-assistant-message。
        generated_payload = json.loads(str(event.get("last-assistant-message", "")))
        generated_title = str(generated_payload.get("title", "")).strip()
    except (json.JSONDecodeError, AttributeError):
        generated_title = ""
    if generated_title:
        subprocess.run(
            [str(NOTIFY_COMMAND), "--update-title", "Codex", truncate_text(generated_title, 60)],
            timeout=15,
            check=False,
        )

# 这个 event 参数提供 Codex notify JSON，用于兼容不同 Codex 通知链的线程字段名称。
def extract_thread_id(event: dict[str, object]) -> str | None:
    """这个函数从兼容的 Codex 线程字段中提取非空线程标识。

    Codex CLI 的原始通知使用 thread-id，而 Codex Desktop 的 Computer Use 通知链会使用
    thread_id；两个来源都必须映射到同一个状态库线程记录。"""
    # 这两个字段名覆盖 Codex CLI 与 Codex Desktop 传递同一线程标识的两种 JSON 格式。
    thread_id_fields = ("thread-id", "thread_id")
    for thread_id_field in thread_id_fields:
        # 这个原始值来自当前字段名，可能缺失、为空或不是字符串。
        raw_thread_id = event.get(thread_id_field)
        # 这个标准化值只接受可用于 SQLite 精确查询的非空字符串标识。
        normalized_thread_id = raw_thread_id.strip() if isinstance(raw_thread_id, str) else ""
        if normalized_thread_id:
            return normalized_thread_id
    return None


def open_read_only_database(database_path: Path) -> sqlite3.Connection | None:
    """这个函数以 SQLite 的只读模式打开活动数据库，并保留数据库自身提供的一致性快照。

    该函数不复制主库或 WAL 文件，因为两个文件分开复制会在 Codex 正在写入时形成不一致副本。
    SQLite 的只读连接会在不修改源数据库的前提下协调 WAL 并读取同一时刻的可见数据。"""
    # 这个数据库 URI 显式禁止写入，且使 SQLite 自己处理活动 WAL 的一致性读取。
    database_uri = database_path.as_uri() + "?mode=ro"
    # 这个连接只在成功建立后持有只读快照；失败分支会立即关闭半初始化连接。
    connection: sqlite3.Connection | None = None
    try:
        connection = sqlite3.connect(database_uri, uri=True, timeout=2.0)
        connection.execute("PRAGMA query_only=1")
        return connection
    except (sqlite3.Error, ValueError):
        if connection is not None:
            connection.close()
        return None


# 这个 event 参数提供 Codex notify JSON，用于定位当前结束事件对应的线程记录。
def lookup_thread_source(event: dict[str, object]) -> str | None:
    """这个函数按兼容的线程标识查询线程类型，返回 'user'、'subagent'、空串或 None。
    读取时使用 SQLite 自身的只读 WAL 快照，避免拆分复制主库与 WAL 造成竞争；任何异常都
    返回 None，交由调用方按“非子 agent”安全放行。"""
    # 这个线程标识连接 notify 事件与状态库中的线程记录。
    thread_id = extract_thread_id(event)
    if not thread_id or not STATE_DB_PATH.exists():
        return None
    # 这个只读连接使用 SQLite 自己协调的 WAL 快照，不会修改用户的实时数据库。
    connection = open_read_only_database(STATE_DB_PATH)
    if connection is None:
        return None
    try:
        # 这个查询结果保存目标线程的来源字段，用于过滤子 agent 结束事件。
        source_row = connection.execute(
            "SELECT thread_source FROM threads WHERE id=?", (thread_id,)
        ).fetchone()
        return source_row[0] if source_row else None
    except sqlite3.Error:
        return None
    finally:
        connection.close()


def is_subagent_turn(event: dict[str, object]) -> bool:
    """这个函数判断结束事件是否来自子 agent 线程。
    一次主对话可能派发多个子 agent，若每个子 agent 结束都弹卡会造成误报，
    因此只有主对话线程（thread_source 非 subagent）才应生成提醒。
    查询失败时返回 False，宁可偶尔多弹一张也不漏掉真正的对话完成。"""
    return lookup_thread_source(event) == "subagent"


# 这个 event 参数提供 Codex notify JSON；这个 current_timestamp 参数允许测试固定通知到达时刻。
def is_recent_memory_worker_turn(
    event: dict[str, object], current_timestamp: int | None = None
) -> bool:
    """这个函数判断结束事件是否紧邻后台记忆作业的执行时刻。

    Codex 的本地记忆会临时借用普通 user 线程，因此 worker_id 不能作为永久黑名单。
    只有作业仍在运行，或者刚在短窗口内结束时，通知才会被判定为内部记忆回合。"""
    # 这个线程标识用于与记忆作业表中的 worker_id 精确匹配。
    thread_id = extract_thread_id(event)
    if not thread_id or not MEMORY_DB_PATH.exists():
        return False
    # 这个当前时间用于限定通知与记忆作业结束之间的关联窗口，并允许隔离测试传入固定时间。
    effective_timestamp = current_timestamp if current_timestamp is not None else int(time.time())
    # 这个最早结束时间排除历史作业，使被借用线程在随后正常回复时恢复提醒能力。
    earliest_finished_timestamp = effective_timestamp - MEMORY_NOTIFICATION_WINDOW_SECONDS
    # 这个只读连接使用 SQLite 自己协调的 WAL 快照，不会修改 Codex 的实时记忆数据库。
    connection = open_read_only_database(MEMORY_DB_PATH)
    if connection is None:
        return False
    try:
        # 这个查询结果仅匹配正在执行或刚刚结束的 memory_* 作业的实际执行线程，而不匹配被整理的主任务 job_key。
        worker_row = connection.execute(
            """
            SELECT 1
            FROM jobs
            WHERE worker_id = ?
              AND kind GLOB 'memory_*'
              AND (
                status = 'running'
                OR finished_at BETWEEN ? AND ?
              )
            LIMIT 1
            """,
            (thread_id, earliest_finished_timestamp, effective_timestamp),
        ).fetchone()
        return worker_row is not None
    except sqlite3.Error:
        return False
    finally:
        connection.close()


def should_suppress_duplicate(client_name: str) -> bool:
    """这个函数对同一客户端五秒内的重复结束事件执行去抖，避免卡片和声音连发。"""
    STATE_DIRECTORY.mkdir(parents=True, exist_ok=True)
    # 这个安全文件名只允许客户端名中的普通字符进入状态路径。
    state_file_name = "last-" + client_name.replace(" ", "_")
    # 这个时间戳文件仅用于本机去抖，不属于仓库配置。
    timestamp_file = STATE_DIRECTORY / state_file_name
    try:
        if time.time() - timestamp_file.stat().st_mtime < 5:
            return True
    except OSError:
        pass
    timestamp_file.touch()
    return False


def main() -> None:
    """这个函数解析 Codex notify 参数，并为正常完成回合创建提醒。"""
    try:
        # 这个事件对象由 Codex notify 的最后一个命令行参数传入。
        notify_event = json.loads(sys.argv[-1])
    except (IndexError, json.JSONDecodeError):
        return
    # 这条首输入消息同时用于标题回退与内部标题生成回合识别。
    first_input = ((notify_event.get("input-messages") or [""])[0] or "")
    if is_title_generation_turn(first_input):
        update_generated_title(notify_event)
        return

    # 这个拦截丢弃子 Agent 与刚结束的记忆 worker 事件，避免内部回合占用去抖时间戳并抢在主回复前弹窗。
    if is_subagent_turn(notify_event) or is_recent_memory_worker_turn(notify_event):
        return

    # 这个客户端名参与去抖，但所有用户可见卡片统一显示为 Codex。
    client_name = str(notify_event.get("client", "unknown"))
    if should_suppress_duplicate(client_name):
        return
    # 这个标题优先使用 App 索引中的真实标题，并在首回合未命名时安全回退。
    card_title = (
        truncate_text(lookup_thread_title(notify_event), 60)
        or truncate_text(first_input, 60)
        or os.path.basename(str(notify_event.get("cwd", "")))
        or "对话"
    )
    # 这个正文显示本轮最后回复的开头，以便用户判断是否需要立即返回对话。
    card_body = truncate_text(str(notify_event.get("last-assistant-message", "")), 120) or "回合完成"
    subprocess.run([str(NOTIFY_COMMAND), "Codex", card_title, card_body], timeout=15, check=False)


if __name__ == "__main__":
    main()
