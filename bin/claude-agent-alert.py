#!/usr/bin/env python3
"""这个 Claude Code hook 从标准输入解析会话事件，并把标题和最后回复交给统一提醒入口。"""

import json
import os
import subprocess
import sys
from pathlib import Path

# 这个脚本目录始终指向仓库的 bin 目录，即使用户通过符号链接调用脚本。
SCRIPT_DIRECTORY = Path(__file__).resolve().parent
# 这个统一入口负责 JSON 转义、Hammerspoon 调用与一次性提示声。
NOTIFY_COMMAND = SCRIPT_DIRECTORY / "agent-notify"


def truncate_text(raw_text: str | None, limit: int) -> str:
    """这个函数压缩空白并把显示文本限制在指定字符数，避免卡片布局溢出。"""
    # 这个标准化文本去除多余空白并兼容缺失消息字段。
    normalized_text = " ".join((raw_text or "").split())
    return normalized_text[:limit] + ("…" if len(normalized_text) > limit else "")


def extract_text(content: object) -> str:
    """这个函数兼容 Claude transcript 中字符串与 content-block 数组两种消息格式。"""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        # 这个文本片段列表只收集具有 text 字段的文本内容块。
        text_fragments = [
            part.get("text", "")
            for part in content
            if isinstance(part, dict) and part.get("type") == "text"
        ]
        return "".join(text_fragments)
    return ""


def parse_transcript(transcript_path: str) -> tuple[str | None, str | None, str | None]:
    """这个函数读取 JSONL transcript，并返回真实标题、首条用户消息和最后助手回复。"""
    # 这三个结果分别提供主标题、老会话回退标题和卡片正文。
    custom_title: str | None = None
    first_user_message: str | None = None
    last_assistant_message: str | None = None
    try:
        with open(transcript_path, encoding="utf-8") as transcript_file:
            for transcript_line in transcript_file:
                try:
                    event = json.loads(transcript_line)
                except json.JSONDecodeError:
                    continue
                if event.get("type") == "custom-title":
                    custom_title = event.get("customTitle") or custom_title
                elif event.get("type") == "user" and first_user_message is None:
                    # 这个候选文本排除系统注入消息，以免它成为用户可见标题。
                    candidate_text = extract_text(event.get("message", {}).get("content")).strip()
                    if candidate_text and not candidate_text.startswith("<") and not event.get("isMeta"):
                        first_user_message = candidate_text
                elif event.get("type") == "assistant":
                    candidate_text = extract_text(event.get("message", {}).get("content")).strip()
                    if candidate_text:
                        last_assistant_message = candidate_text
    except OSError:
        pass
    return custom_title, first_user_message, last_assistant_message


def main() -> None:
    """这个函数解析 hook 输入，并根据 Stop 或 Notification 事件生成对应卡片内容。"""
    try:
        # 这个事件对象由 Claude Code 通过标准输入提供。
        hook_event = json.load(sys.stdin)
    except (json.JSONDecodeError, OSError):
        hook_event = {}

    # 这三个会话字段在 transcript 不可读取时仍然允许安全回退。
    custom_title: str | None = None
    first_user_message: str | None = None
    last_assistant_message: str | None = None
    transcript_path = hook_event.get("transcript_path", "")
    if transcript_path and os.path.exists(transcript_path):
        custom_title, first_user_message, last_assistant_message = parse_transcript(transcript_path)

    # 这个标题优先使用 UI 真实标题，其次使用首条用户消息和工作目录名称。
    card_title = (
        truncate_text(custom_title, 60)
        or truncate_text(first_user_message, 60)
        or os.path.basename(hook_event.get("cwd", ""))
        or "会话"
    )
    if hook_event.get("hook_event_name") == "Notification":
        # 这个通知正文指示 Claude Code 正在等待用户确认。
        card_body = "⚠ " + (truncate_text(hook_event.get("message", ""), 116) or "等你确认")
    else:
        card_body = truncate_text(last_assistant_message, 120) or "回复完成"
    subprocess.run([str(NOTIFY_COMMAND), "Claude", card_title, card_body], timeout=15, check=False)


if __name__ == "__main__":
    main()
