#!/usr/bin/env python3
"""这个 Codex 事件处理器从 notify JSON 提取标题与最后回复，并生成顶部提醒卡片。"""

import json
import os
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
    thread_id = str(event.get("thread-id", ""))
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
