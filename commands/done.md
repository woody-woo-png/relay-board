---
description: Mark the current task as done (English alias of /작업완료)
argument-hint: "[task name or number]"
---
Follow the relay-board skill (load it with the Skill tool if it isn't loaded yet). The user wants a task marked as done right now — don't wait for a closing signal.

Which task: `$ARGUMENTS` if given (a title or a number from the last board list), otherwise the task bound to this window. If neither, show the active tasks as a numbered list (like `/작업판`) and ask which one — one line.

Then finish it exactly as in skill section 5 (time once, Read, one Write or two Edits for frontmatter + 기록, the exact move command `tasks/` → `done/` from skill section 1, rebind this window to `task=none` if it was this window's task) and end with the finish line:

`✅ "작업명" 완료로 옮겼어요 — 다음 일은 /clear 후 시작하세요 (아니면 "다시 열어"라고 해 주세요)`

(`lang=en`: use the English line from the skill.)
