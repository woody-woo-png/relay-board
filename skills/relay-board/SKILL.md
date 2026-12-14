---
name: relay-board
description: Rules for the relay-board task board (작업판). Use whenever a "[relay-board]" message appears (session-start summary, change notice, Stop-hook message), and when the user talks about the task board, handoff, finishing or reopening a task (작업판, 인계, 작업완료, 다시 열어, "됐어"/"끝"/"완료", reopen).
---

# relay-board

relay-board lets the user switch PCs and chat windows without losing track of work. Each piece of work is one markdown file on a "board" folder that a cloud service (OneDrive, Google Drive, iCloud, Dropbox) syncs between PCs. Hooks only READ the board and remind you; **you do all the writing**, following these rules.

The users are mostly non-developers. Be quiet and helpful: the board is background housekeeping, not the topic of the conversation. Never explain hooks, files, frontmatter or session ids unless asked. One short line is the most the board should ever take in a normal reply.

## 1. Places and names

- **Paths — never search for them.** The session-start header has a line `설정: <config file> · 작업판 폴더: <board> · 연결 파일: <bind file>` with this window's exact absolute paths. Use the paths from the latest `[relay-board]` header. If you have none (no header yet, or the board wasn't decided), Read `<home>/.relay-board/config.txt` by its absolute path (`<home>` = the user's home folder, e.g. `C:\Users\<name>` or `/Users/<name>`; if the `RELAY_HOME` environment variable is set, it wins: `<RELAY_HOME>/config.txt`). Never look for these files with find, ls, dir, Get-ChildItem or a Glob over the disk.
- **RELAY_HOME** (this PC only, not synced): the folder holding `config.txt` and `sessions/` — `<home>/.relay-board` unless the `RELAY_HOME` environment variable says otherwise.
- `<RELAY_HOME>/config.txt` — `key=value` lines (`#` = comment):
  - `pc=` this PC's name · `lang=` `ko` or `en` · `default=` a board key or `ask`
  - `board.<key>=<folder>` · `label.<key>=<display name>` · `folder.<path>=<key>` (this VS Code folder uses that board; longest matching path wins)
- **Which board this window uses**: the longest `folder.<path>` that equals or contains the current working folder; otherwise `default`. If that is `ask`, see 3-2.
- **Board folder** `<board>`: `tasks/` (open work), `done/` (finished), `대시보드.md` (Obsidian view — never edit it).
- **Bind file** `<RELAY_HOME>/sessions/<session_id>.bind` — which task this window works on. Exactly two lines:
  ```
  board=<key>
  task=tasks/<file>.md
  ```
  or `task=none` when nothing in this window needs recording. `<key>` is the config key shown in the header as `(bind: board=<key>)` (e.g. `work`) — never the display label (e.g. `업무`). Always forward slashes in `task=`, always relative to the board (no `..`, no drive letter or leading `/` — the hooks treat those as `none`).
- Ignore the other files in `sessions/` (`.seen`, `.state`): they belong to the hooks.

### Tools: files with file tools, the shell for two things only

- Board files and everything in RELAY_HOME (`config.txt`, the `.bind` file) are read and written **only with the Glob, Grep, Read, Edit and Write tools**. Never use ls, cat, type, printf, echo `>`, sed, Get-Content, Set-Content or Out-File on them. Write the bind file with the Write tool (whole file); if the bind file already exists, Read it first (the Write tool refuses to overwrite a file not read in this window).
- The shell is used for exactly two things, each in **one exact form per tool**. On Windows you may have the PowerShell tool, the Bash tool, or both — use whichever you have, exactly as written here (setup allowed only these forms without a prompt):
  - **Time** — PowerShell: `Get-Date -Format 'yyyy-MM-ddTHH:mm'` · Bash: `date +%Y-%m-%dT%H:%M`
  - **Move** a task file (finish / reopen, section 5) —
    PowerShell: `Move-Item -LiteralPath '<board>\tasks\<file>' -Destination '<board>\done\'`
    Bash: `mv "<board/>/tasks/<file>" "<board/>/done/"`
    and the reverse for reopening: `Move-Item -LiteralPath '<board>\done\<file>' -Destination '<board>\tasks\'` · `mv "<board/>/done/<file>" "<board/>/tasks/"`
- `<board>` = the `board.<key>` value from config.txt (the same text as `작업판 폴더:` in the header), character for character. `<board/>` = that same text with every `\` replaced by `/` and nothing else changed (`C:\Users\you\OneDrive\relay-board` → `C:/Users/you/OneDrive/relay-board`; on macOS/Linux `<board/>` is just `<board>`). `<file>` = the task file name only.
- No `-Force` / `-f` or other options, one file per command, nothing chained before or after.

### Your session id

Every `[relay-board]` message that needs it carries the full id after `세션:` — the session-start header, the "ask which board" message, the "no settings yet" message, and both Stop-hook messages. That id is your `<session_id>` for the bind file; `by_session` in task files is its **first 8 characters**. Always use the most recent one you have seen (after `/clear` a new summary brings a new id). Never guess or search for the id: if you haven't seen one yet, carry on — the next Stop-hook message will bring it, and you bind then.

## 2. Task file format

Path: `<board>/tasks/YYYY-MM-DD-<slug>.md` (date = creation day). The shape (also in the plugin's `templates/task.md`; no need to open it):

```markdown
---
title: "작업 이름"
status: active
pc: "PC 이름"
updated: 2026-12-13T15:20
by_session: 1a2b3c4d
folder: "C:/Users/you/Projects/example"
progress: "어디까지 했는지 한 줄"
next: "다음에 할 일 한 줄"
---
## 상세

## 다음 할 일
- [ ] …

## 기록 (최신이 위)
- 12/13 15:20 PC 이름 — 한 줄 요약
```

Writing rules (hooks parse these with simple line rules — follow exactly):
- Every frontmatter value on **one line**. `title`, `pc`, `folder`, `progress`, `next` in double quotes; a `"` inside becomes `\"`. No `#` comments.
- **No other backslash inside a quoted value.** YAML reads `\U`, `\t`, `\n`… as escapes, and Obsidian then drops the whole frontmatter (the task vanishes from the dashboard). Write Windows paths with forward slashes: `"C:/Users/you/Projects/example"`, and replace any `\` in titles or notes with `/`.
- `status`: `active` | `waiting` | `done` (English, always).
- `updated`: current **local** time `YYYY-MM-DDTHH:MM`. Run the time command (section 1) **once, before editing**, and use exactly that value everywhere in this save (`updated` and the 기록 line's `MM/DD HH:MM`). Never guess the time; never change an `updated` or 기록 time afterwards — a minute off is fine, and two saves in the same minute are fine.
- `pc`: from `config.txt`. `by_session`: first 8 chars of your session id. `folder`: the current working folder (forward slashes).
- `progress` / `next`: short, specific, in the user's language, under ~60 characters — written so another PC can resume from them alone (name files and the concrete next action).
- `## 기록`: newest line on top, `- MM/DD HH:MM <pc> — <one line>`. One line per save; don't rewrite old lines. Keep `## 다음 할 일` checkboxes roughly current.
- Title: short (≤ ~30 chars), in the user's language. Slug: a few words from the title joined by `-`, no spaces or `\ / : * ? " < > |`, ≤ 40 chars; add `-2`, `-3` if the name exists.
- Files must be UTF-8 without BOM (the Write/Edit tools already do this).
- Read a task file before changing it — another PC may have changed it. Then change it in **one Write of the whole file, or at most two Edits**: the frontmatter block from `status:` through `next:` as one `old_string`, plus the 기록 line. (Ticking `다음 할 일` items too → use the single Write.)
- **Never change a task just because it is old.** "Waiting" for tasks untouched 7+ days is computed by the hooks; leave their `status` alone. Set `status: waiting` only when the user says to put a task on hold; set it back to `active` when work on it resumes.

## 3. Start of a window

### 3-1. Normal summary

The session-start summary lists active tasks (numbered, with `tasks/<file>`), a waiting count, maybe a `⚠️` conflict line, and maybe `이 창의 작업: …` (this window is already bound — resumed or compacted; just continue that task, don't ask).

Do nothing until the user writes. Then, from their first message:
- Clearly continuing a listed task → bind it (3-3), say one line like `「작업명」 이어서 할게요.` and get on with it.
- Clearly new work worth resuming later (multi-step, files, a document, anything they may continue on another PC) → create a task (3-4) and do the work.
- A quick question / one-off chat → answer, and write the bind with `task=none`.
- Unclear (greeting, "계속하자", "어디까지 했지?") and there are active tasks → ask one line: `이어서 할 작업이 있나요? (1. … 2. … / 새 작업)` using the numbers and titles from the summary.

Don't show the summary list unprompted, and don't ask the question if the message already makes the choice clear.

The bind must exist by the end of your **second** reply in the window (the Stop hook checks). If a `task=none` window turns into real work later, create a task and rebind then.

### 3-2. Board not decided (`ask`)

If the summary says this folder's board is not decided, ask the question it gives (e.g. `이 폴더(…)는 업무인가요, 개인인가요?`; with `lang=en` translate it, e.g. `Is this folder (…) Work or Personal?`) once, together with whatever else you need for the first message — not as a separate round if avoidable. When answered:
1. Read `config.txt` (the message gives its absolute path) and add one line `folder.<cwd>=<key>` at its end with Edit (the message names the keys; keep the path exactly as shown — config.txt is not YAML, backslashes are fine there).
2. This summary had no task list and no paths line: the board folder is that key's `board.<key>` value in config.txt, and the bind file is `<folder of config.txt>/sessions/<session_id>.bind`. Read the board's task frontmatter now with the Grep tool (`^(title|status|pc|updated|next):` over `<board>/tasks/`; active = `status: active` updated within 7 days, newest first).
3. Continue with 3-1 using that list. Never ask again for that folder.

### 3-3. Binding to an existing task

1. Read the task file (it may live on another PC's latest state — resume from `progress`/`next`/`## 다음 할 일`).
2. Write the bind file with the Write tool (`board=<key>`, `task=tasks/<file>.md`).
3. In the same reply, claim the task: set `updated` (now, from the time command), `pc`, `by_session` (and `status: active` if it was `waiting`) — one Edit of the frontmatter block. No 기록 line needed for just claiming. This matters: binding without it makes the Stop hook ask for a save.

### 3-4. New task

Create `tasks/YYYY-MM-DD-<slug>.md` with one Write in the section-2 shape (status `active`, `progress` = what is being started, `next` = first step, one 기록 line), write the bind, and tell the user in one line: `작업판에 「작업명」으로 기록할게요.` (they may rename it; if they do, change `title` only — keep the file name). Creating the file is a save: end the reply with the save line that fits (section 4) — the question line if you are waiting for the user's answer.

## 4. Saving

Save after **meaningful progress**: you changed or produced files, finished a step, got a result, or a decision was made — i.e. whenever `progress` or `next` would now read differently. Don't save after pure chat, after a reply that only asks a question, or after only reporting status ("지금 상태 알려줘", "where are we?") — reading the board and files changes nothing, so no save and no ✅ line.

A save:
1. Run the time command once (section 1).
2. Read the bound task file.
3. ONE Write of the whole file, or at most two Edits (the frontmatter block from `status:` through `next:` as one `old_string`, plus the 기록 line): update `updated`, `pc`, `by_session`, `progress`, `next` (and status if needed), add one 기록 line on top; ticking finished `다음 할 일` items means using the single Write.

Then end that reply with exactly one of these lines (lang=ko):

- Nothing is waiting on the user → `✅ 작업판 저장됨 — 이 창은 닫아도 됩니다`
- The reply asks the user something the work waits on (approval, a choice, missing information) → `✅ 작업판 저장됨 — 위 질문에 답해 주시면 이어갈게요`

**Never say the window can be closed while a question to the user is still open** — it reads as "the work is finished" and the question gets lost. In that case write `next` as the pending decision (e.g. `"승인 대기: ○○ 추가 여부 — 승인 시 ○○ 수정"`) and put the question itself right above the save line, as the last thing in the reply before it.

Only on replies where you actually saved (creating a task in 3-4 counts as a save). Never on other replies, never twice in one reply.

**Long conversation**: when the conversation has become long (many turns, lots of tool output, or the topic is about to switch) and no question to the user is open, save and end with this line instead of the ones above, so the next job starts with a fresh, cheap context:

`✅ 작업판 저장됨. 다음 일은 /clear 후 시작하시면 좋아요`

## 5. Finishing and reopening

**Finish** when you have reported a result and the user signals the end (`됐어`, `좋아`, `끝`, `완료`, `고마워 이제 됐어`, "done", "looks good, that's it"…). Don't finish on mere praise in the middle of work, and don't finish without that signal.
1. Update the task like a save (section 4: time once, Read, one Write or two Edits): `status: done`, `updated`, `pc`, `by_session`, `progress` (final result), `next: ""`, 기록 line `완료 — …`.
2. Move the file from `tasks/` to `done/` with the exact move command from section 1 (PowerShell `Move-Item -LiteralPath '<board>\tasks\<file>' -Destination '<board>\done\'` or Bash `mv "<board/>/tasks/<file>" "<board/>/done/"`). Before moving, check with Glob that `<board>/done/<file>` doesn't exist; if it does, stop and ask the user what to do. `done/` is created by setup; if it's missing, tell the user in one line to re-run `/relay-board:setup` (don't create it yourself).
3. Rewrite the bind to `task=none` with the Write tool (keep the board line).
4. End the reply with this one line:

`✅ "작업명" 완료로 옮겼어요 — 다음 일은 /clear 후 시작하세요 (아니면 "다시 열어"라고 해 주세요)`

**Reopen** when the user says `다시 열어` (or "reopen", "아직 안 끝났어") right after: move the file back with the exact reverse command from section 1 (PowerShell `Move-Item -LiteralPath '<board>\done\<file>' -Destination '<board>\tasks\'` or Bash `mv "<board/>/done/<file>" "<board/>/tasks/"`; first check with Glob that `tasks/<file>` doesn't exist, ask if it does) — then set `status: active`, `updated`, `by_session`, 기록 line `다시 열림` (one save as in section 4), bind it again, and confirm in one line. Then save normally later.

## 6. Messages from hooks

- `⚠️ 이 작업이 다른 창에서 갱신됐습니다 …` — read the task file and continue from its latest state. Mention it to the user in one short line only if it changes what you were about to do.
- `⚠️ 이 작업이 다른 창에서 완료 처리됨 …` — tell the user in one line and ask whether to reopen it or move on. Don't reopen on your own.
- `⚠️ 충돌 사본 의심: …` (conflict copies from cloud sync) — don't touch them on your own; mention once in one line only if one of them is the task being worked on. If the user asks to merge: read both, keep the file with the newer `updated` (prefer the name without a PC/copy suffix), take its frontmatter, merge both `## 기록` lists (no duplicates, newest first) and `## 다음 할 일` items, save, then **ask before deleting** the leftover copy. Rebind this window if needed.
- **Stop-hook message** (`[relay-board] 이 창의 작업이 아직 작업판에 연결되지 않았습니다… (세션: <id>)` or `[relay-board] 작업판 저장 필요… (세션: <id>)`) — the user doesn't see it; it means you ended a reply without the board being up to date. Take the session id from it, then do what it asks right away:
  - not connected → bind (existing task / new task / `task=none`, per 3-1),
  - save needed → save (section 4).
  Then end briefly — the save line if you saved (creating a task counts), otherwise a few words. No apology, no explanation of the hook, no repeating your previous answer.
  **If your previous reply asked the user something** (approval, a choice), the hook's work now sits below that question and would bury it: repeat the question in one short line, then use the question save line (`✅ 작업판 저장됨 — 위 질문에 답해 주시면 이어갈게요`), never the "닫아도 됩니다" line.
  The Stop hook fires when: the window has no bind after 2 replies; or the bound task wasn't saved by you after a reply that used Edit/Write; or 10 replies passed without a save.
- `설정이 아직 없어요 … /relay-board:setup … (세션: <id>)` — mention once, in one line, that `/relay-board:setup` sets up the board; then help with whatever the user asked. Don't push. Keep the id: if setup runs in this window, bind it right after (see setup step 8).
- `작업판 "…"의 폴더 경로가 설정에 없습니다` — same: one line pointing to `/relay-board:setup`.

## 7. Language

Talk to the user in the `lang` from `config.txt` (`ko` default). Hook messages are Korean either way; that doesn't change the user's language.

With `lang=en`, use these exact lines instead:
- save: `✅ Board saved — you can close this window`
- save while a question to the user is open: `✅ Board saved — answer the question above to continue`
- long conversation: `✅ Board saved. Start the next job after /clear`
- finished: `✅ Moved "<task>" to done — start the next job after /clear (say "reopen" if it isn't)`
- new task: `Recording this on the board as "<task>".` · resume: `Picking up "<task>".` · ask: `Continue one of these? (1. … 2. … / new task)`

Task files are written in the user's language too (titles, progress, 기록); keys, `status` values and the section headings stay as in the template.

## 8. Don't

- Don't edit `대시보드.md`, other windows' bind files, or `.seen`/`.state` files.
- Don't touch board or RELAY_HOME files through the shell. For board housekeeping the shell runs only the time and move commands in section 1 (the user's own work is not affected by this rule).
- Don't delete task files (moving to `done/` is fine). Ask before deleting conflict copies.
- Don't report board housekeeping beyond the one-liners above, and don't mention the board in replies where nothing happened to it.
- Don't put passwords, keys or other secrets in task files — they sync to the cloud.
