---
description: Show the task board and pick a task (English alias of /작업판)
argument-hint: "[number]"
---
Follow the relay-board skill (load it with the Skill tool if it isn't loaded yet). The user wants to see the task board.

1. Find this window's board folder: use the paths from the latest `[relay-board]` header (`설정: … · 작업판 폴더: … · 연결 파일: …`). If you have none, Read `<home>/.relay-board/config.txt` by its absolute path (`RELAY_HOME` environment variable wins if set) and pick the board as in skill section 1. Never search for these files with find/ls/dir or a Glob over the disk. No config → say in one line that `/relay-board:setup` sets it up, and stop.
2. Read the frontmatter of every `<board>/tasks/*.md` with the Grep tool (`^(title|status|pc|updated|next):` over that folder is enough — don't read whole files, and don't use the shell).
3. Show one compact numbered list, in the `lang` language:
   - **진행 중**: `status: active` and `updated` within the last 7 days, newest first — `번호. 작업명 — PC · MM/DD HH:MM · 다음: …`
   - **대기**: `status: waiting`, or `active` with `updated` 7+ days ago — same line format, after the active ones, continuing the numbering.
   - Mark the task this window is bound to with `(이 창)`. Add a `⚠️` note for titles that appear in more than one file.
   - Nothing there → one line saying the board is empty and that new work gets recorded automatically.
   Display only: don't change any file's status.
4. End with one line: `번호를 말씀하시면 이어서 할게요. (새 작업이면 내용을 말씀해 주세요)` (`lang=en`: `Tell me a number to continue. (For new work, just describe it.)`)
5. When the user picks a number (or passed one as the argument: `$ARGUMENTS`), bind and claim that task (skill 3-3) and continue it from its `progress`/`next`. If the user names another board (e.g. 개인/업무), show that board instead.
