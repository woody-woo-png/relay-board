---
description: relay-board 처음 설정 (PC 이름·작업판 폴더) — First-time setup for this PC
---
Set up relay-board on this PC by talking with the user. They are usually not developers: ask **one short question at a time**, offer a sensible default they can accept with "응/네/ok", use plain words (no "frontmatter", "hook", "RELAY_HOME"). Talk in the user's language. Re-running setup must be safe: never delete anything, never overwrite an existing board.

Plugin folder (Claude Code fills this in when it can): `${CLAUDE_PLUGIN_ROOT}`

## 0. Before asking

- RELAY_HOME = the `RELAY_HOME` environment variable if set, else `~/.relay-board` (Windows `C:\Users\<name>\.relay-board`).
- Try to Read `<RELAY_HOME>/config.txt` by its absolute path (never search for it with find/ls/dir or a Glob over the disk). If it exists, show the current settings in 2–4 plain lines, and ask what to change. Then only ask about that; keep everything else.
- Find the plugin's `templates/` folder (needed in step 6):
  1. If the "Plugin folder" line above shows a real path (not the literal text `${CLAUDE_PLUGIN_ROOT}`) and `<that>/templates/대시보드.md` exists, use it.
  2. Else read `~/.claude/plugins/installed_plugins.json`, take `installPath` of the entry whose name starts with `relay-board@`, and use `<installPath>/templates/` if it exists.
  3. Else (a local "directory" marketplace serves the plugin straight from its folder) read `~/.claude/plugins/known_marketplaces.json` and try `<installLocation>/templates/` of the marketplace that holds relay-board.
  4. Else search: Glob `**/relay-board/templates/대시보드.md` under `~/.claude/plugins/`.
  5. Not found → continue without the dashboard and mention in the final summary that `대시보드.md` can be copied later from the plugin's `templates/` folder.

## 1. PC name

Ask: `이 PC를 뭐라고 부를까요? (예: 집 노트북, 회사 노트북)` — suggest the computer name as a default. This name appears on the board so the user can tell which PC did what.

## 2. Board folder(s)

Ask: `작업판을 어느 폴더에 둘까요? OneDrive·Google Drive·iCloud·Dropbox처럼 PC끼리 동기화되는 폴더여야 다른 PC에서도 보입니다.` Accept a pasted path.
- If the folder's own name isn't `relay-board`, use `<that folder>/relay-board` and say so in the same breath.
- If the path contains `'`, `"`, `` ` `` or `$`, don't accept it: say in one line that these characters break the move command and ask for a folder whose path has none of them (renaming the folder or picking a parent folder both work).
- If the path doesn't look like a synced folder (no OneDrive / Google Drive / Dropbox / iCloud / `Mobile Documents` / `CloudStorage` in it), mention once that other PCs won't see it unless it syncs; go on if the user confirms.
- If the parent folder doesn't exist, ask again.
- On every other PC the user must pick the **same** synced folder — say this in the final summary.

Then ask: `업무용·개인용으로 작업판을 나눌까요? (보통은 하나면 충분해요)`
- One board → key `main`, label `작업판` (`lang=en`: `Board`).
- Two boards → ask the second folder the same way. Keys `work` and `personal`, labels `업무` and `개인` (en: `Work`, `Personal`) unless the user prefers other names. Keys: lowercase ASCII letters, digits, `-` only.

## 3. Default board (only with two boards)

Ask: `이 PC에서는 보통 어느 쪽 일을 하나요? (업무만 / 개인만 / 폴더마다 다름)`
- 업무만 → `default=work`; 개인만 → `default=personal`; 폴더마다 다름 → `default=ask` (Claude asks once per new VS Code folder and remembers it).
- With `ask`, offer to register the current VS Code folder now (`folder.<current folder>=<key>`).
- One board → `default=main`, no question.

## 4. Language

Default to the language of this conversation. Don't ask separately — show it in the confirmation (`대화 언어: 한국어`) so the user can change it. Values: `ko`, `en`.

## 5. Confirm, then write config.txt

Show the plan in up to 5 short lines (PC name, board folder(s), default, language) and ask `이대로 저장할까요?`. Then write `<RELAY_HOME>/config.txt` with the Write tool (UTF-8, no BOM), one `key=value` per line, no quotes around values, paths exactly as the OS writes them (Windows backslashes are fine). Keep any existing `folder.` lines when re-running. Example:

```
# relay-board settings for this PC (written by /relay-board:setup)
pc=집 노트북
lang=ko
default=ask
board.work=C:\Users\you\OneDrive\Work\relay-board
label.work=업무
board.personal=C:\Users\you\OneDrive\Personal\relay-board
label.personal=개인
```

## 6. Create the board folder(s)

For each board: create `<board>/tasks/` and `<board>/done/` with one shell command (PowerShell `New-Item -ItemType Directory -Force -Path '<board>\tasks','<board>\done' | Out-Null`; sh `mkdir -p "<board>/tasks" "<board>/done"`). Existing folders and files stay as they are — another PC may have created them already.

If `<board>/대시보드.md` doesn't exist yet, Read `templates/대시보드.md` from the plugin (step 0) and Write it there unchanged. Never overwrite an existing `대시보드.md`.

Also create the folder `<RELAY_HOME>/sessions/` (same kind of shell command).

## 7. Permissions (so the board is saved without a prompt every time)

Read `~/.claude/settings.json` (it may not exist). Rules to add to `permissions.allow`:

- For **each board folder** and for **RELAY_HOME**: `Read(<path>/**)`, `Edit(<path>/**)`, `Write(<path>/**)`
- Getting the time on every save. On Windows Claude may have the PowerShell tool, the Bash tool or both, so add both forms there:
  - **Windows** (two rules): `PowerShell(Get-Date *)` and `Bash(date *)`
  - **macOS / Linux** (one rule): `Bash(date *)`
  Use the same pattern style as existing entries in the file (e.g. if it has `Bash(git status *)`, this form matches; if it uses the older `Bash(git status:*)` form, write `Bash(date:*)`).
- Moving a task between `tasks/` and `done/` — **only moves whose source is inside the board**. `<board>` must be the `board.<key>` value from config.txt **character for character**, and `<board/>` is that same text with every `\` replaced by `/` and nothing else changed (the skill builds the move commands from exactly these two texts):
  - **Windows** (four rules per board): `PowerShell(Move-Item -LiteralPath '<board>\tasks\*)`, `PowerShell(Move-Item -LiteralPath '<board>\done\*)`, `Bash(mv "<board/>/tasks/*)`, `Bash(mv "<board/>/done/*)` — e.g. for `C:\Users\you\OneDrive\Docs\relay-board`: `PowerShell(Move-Item -LiteralPath 'C:\Users\you\OneDrive\Docs\relay-board\tasks\*)` and `Bash(mv "C:/Users/you/OneDrive/Docs/relay-board/tasks/*)`
  - **macOS / Linux** (two rules per board): `Bash(mv "<board>/tasks/*)` and `Bash(mv "<board>/done/*)` (here `<board/>` is the same as `<board>`)
  Never add a general `Move-Item *` or `mv *` rule. Inside settings.json these are JSON strings: write each `\` as `\\` and each `"` as `\"`.

Path form inside the rules:
- **Windows**: `//<drive letter, lowercase>/` + the rest with forward slashes. `C:\Users\you\OneDrive\Docs\relay-board` → `Edit(//c/Users/you/OneDrive/Docs/relay-board/**)`. Use the same form for RELAY_HOME (`//c/Users/you/.relay-board/**`). Non-ASCII folder names stay as they are.
- **macOS / Linux**: under the home folder use `~/…` (e.g. `Edit(~/Library/Mobile Documents/com~apple~CloudDocs/relay-board/**)`, `Edit(~/.relay-board/**)`); elsewhere use `//` + the absolute path without its leading slash (`//Volumes/Data/relay-board/**`). (A single leading `/` would mean "relative to the settings file" in Claude Code, so don't use it.)

Before editing, tell the user in **one line** what you'll add, with the real count — **Windows**: 3 for RELAY_HOME + 2 time rules + 7 per board (3 read/edit/write + 4 move) = 12 for one board, 19 for two; **macOS / Linux**: 3 + 1 time rule + 5 per board (3 + 2 move) = 9 for one board, 14 for two. E.g. on Windows: `작업판을 매번 묻지 않고 저장하도록 ~/.claude/settings.json에 허용 규칙 12줄(작업판·설정 폴더 읽기·쓰기, 시각 확인, 작업판 안 파일 이동)을 추가할게요.` Then edit with the Edit tool (or Write if the file doesn't exist): only **add** entries that aren't already there, create `permissions` / `allow` if missing, keep every other setting and the file's formatting; make sure the result is valid JSON. Never remove or reorder existing entries. If the user says no, skip this step (saving will then ask for permission each time).

## 8. Finish

Summarize in up to 4 lines, e.g.:
- `설정 끝! 이 PC: 집 노트북 · 작업판: C:\…\relay-board`
- `다른 PC에서도 /relay-board:setup 을 실행하고 같은 폴더를 고르면 작업이 이어집니다.`
- `옵시디언에서 대시보드.md를 열면 진행 상황을 표로 볼 수 있어요 (Dataview 플러그인 필요).`
- `지금 /clear 하거나 새 창을 열면 작업판이 켜집니다.`

Right after config.txt is written, bind this window so the Stop hook stays quiet: write `<RELAY_HOME>/sessions/<session id>.bind` with the Write tool (Read it first if it already exists), containing `board=<default key, or the first board key if default=ask>` and `task=none`. The session id is the one after `세션:` in the relay-board message of this window (the "no settings yet" message at start, or a later Stop-hook message); if none has arrived yet, bind as soon as one does (relay-board skill, section 1).
