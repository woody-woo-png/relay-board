# relay-board

Switch between PCs and chat windows, and Claude Code picks up where it left off.

[한국어](README.md)

## Sound familiar?

- You keep several chat windows open and can't tell **which one is current**
- You did the same work in another window, and this one **doesn't know how far it got**
- You're not sure **whether you can close** this chat window
- You don't know **when to use `/clear`**
- Moving from the work PC to home means **writing a handoff note by hand**

With relay-board:

- A new window starts with Claude already knowing your active tasks, including work done on other PCs
- When another window updates the same task, Claude in this window notices
- After a save, Claude ends with `✅ Board saved — you can close this window`. See that line, and it's safe to close
- When a task is finished, Claude moves it to done and tells you to `/clear` before the next one
- Claude writes the handoff notes itself. Commands are only for emergencies

## How it works

relay-board keeps one note file per piece of work in a synced folder (the "board") such as OneDrive, Google Drive, iCloud or Dropbox. When you open a new chat window or move to another PC, Claude reads those notes and continues from "how far we got and what's next". Claude saves and closes tasks on its own.

## Who it's for

- Non-developers who use Claude Code for office work (reports, spreadsheets, email) and some simple coding
- People who keep several chat windows open and lose track of "what was this window doing?"
- People who move between a work PC and a home laptop and continue the same work
- People who want an at-a-glance table of progress in Obsidian (optional)

The commands and messages are Korean-first; English works too (see [Language](#language)).

## Screens

A real session (Korean UI; the tasks are made-up demo tasks). In a fresh window the user only typed "let's continue what we did yesterday". Claude read the board, pointed out which task was worked on yesterday, offered both tasks, continued the chosen one and saved it — ending with "✅ Board saved — you can close this window". The `[집 노트북]` ("home laptop") and `자체 점검` ("self-check") lines come from the author's personal settings.

<img src="docs/images/real-session.png" alt="Real session: picking up a task and saving it" width="640">

The board in Obsidian (fictional data):

![Dashboard example](docs/images/dashboard-example.svg)

What Claude receives when you open a new chat window on another PC (fictional data). This goes to Claude only; it doesn't appear on your screen:

![New window example](docs/images/session-start-example.svg)

<details>
<summary>If the images don't show (text example)</summary>

When a window opens, Claude automatically receives a summary like this. It is not shown on your screen.

```text
[relay-board] PC: Work PC · 작업판: Work (bind: board=work) · 세션: 5e2f…
설정: C:\Users\you\.relay-board\config.txt · 작업판 폴더: C:\Users\you\OneDrive\Work\relay-board · 연결 파일: C:\Users\you\.relay-board\sessions\5e2f….bind
진행 중 (최근순):
1. Monthly report draft | Home laptop · 12/13 21:40 | 다음: Fill the tables in chapter 4 (tasks/2026-12-10-monthly-report.md)
2. Quote comparison sheet | Work PC · 12/12 17:05 | 다음: Check the total formulas (tasks/2026-12-12-quote-compare.md)
대기 1건 (7일 이상 손대지 않음 포함)
```

(The hook's own lines are in Korean either way; Claude reads them and talks to you in your language.)

The conversation goes like this:

```text
You:    Let's continue what we did yesterday
Claude: Continue one of these? (1. Monthly report draft  2. Quote comparison sheet / new task)
You:    1
Claude: Picking up "Monthly report draft". You wrote up to chapter 3 on the home laptop;
        I'll start with the tables in chapter 4.
        … (work) …
        ✅ Board saved — you can close this window
```

</details>

## Install

You need Claude Code and a folder that syncs between your PCs (OneDrive, Google Drive, iCloud or Dropbox). Nothing else needs to be installed. Obsidian is only needed if you want the table view.

### Step 1. Install the plugin

**If you use Claude Code in VS Code** (the VS Code extension has no `/plugin` command, so you add it to the settings file)

1. Open the settings file. On Windows press `Win + R`, paste this, and press OK:
   ```
   notepad %USERPROFILE%\.claude\settings.json
   ```
   If Notepad asks whether to create a new file, click `Yes`.
   On a Mac, in Terminal: `touch ~/.claude/settings.json && open -e ~/.claude/settings.json` (creates the file if it's missing and opens it).
2. **Back it up first.** Copy the whole content and save it somewhere else, so you can undo a mistake.
3. If the file is empty, paste this as is:
   ```json
   {
     "extraKnownMarketplaces": {
       "relay-board": {
         "source": { "source": "github", "repo": "woody-woo-png/relay-board" }
       }
     },
     "enabledPlugins": {
       "relay-board@relay-board": true
     }
   }
   ```
   If it already has content, put the two blocks `"extraKnownMarketplaces"` and `"enabledPlugins"` inside the outermost `{ }`, with a comma (`,`) after the entry before them. If `"enabledPlugins"` already exists, just add the line `"relay-board@relay-board": true` inside it, separated by a comma. The same name must not appear twice.
4. Save, then quit and restart VS Code.
5. Type `/작업판` in the Claude Code input box. If `relay-board:작업판` appears in the list, it's installed. If not, check that `settings.json` was saved (commas and matching braces) and restart VS Code once more.

**If you use Claude Code in a terminal**

```
/plugin marketplace add woody-woo-png/relay-board
/plugin install relay-board@relay-board
```

### Step 2. First-time setup (once per PC)

In a new chat window, type:

```
/relay-board:setup
```

Claude asks one thing at a time:

1. A name for this PC (e.g. Home laptop, Work PC)
2. The folder for the board — it must be inside a synced folder so your other PCs see it
3. Whether to keep separate work and personal boards (one is usually enough)

It shows a short summary and asks before saving. It also adds allow rules to Claude Code's settings so you aren't asked for permission on every save, and tells you in one line what it will add before doing so (see [Permissions](#permissions-added-by-setup)).

When setup is done, type `/clear` or open a new window. The board is active from then on.

**On your other PCs**, repeat steps 1 and 2 and pick **the same synced folder** as the board. (The start of the path may differ per PC; it just has to be the same synced folder.)

### Viewing in Obsidian (optional)

Setup creates `대시보드.md` (the dashboard) in the board folder. Open the board folder (or a vault that contains it) in Obsidian, then `Settings → Community plugins → Browse → Dataview → Install → Enable`, and you get the tables shown above. Without Obsidian you can still open the note files in `tasks/` with any text editor.

## What happens automatically

Normally you don't type any command.

1. **Picking up when a window opens** — a new chat window hands Claude the list of active tasks (last 7 days, up to 10). If your first message is unclear, Claude asks once: "Continue one of these? (1. … 2. … / new task)". New work gets a new entry on the board.
2. **Changes from other windows** — if the same task was changed in another window or on another PC, the next time you write in this window Claude reads the latest state and continues from it. If nothing changed, nothing happens.
3. **Auto save** — after it changes files or finishes a step, Claude saves to the board and ends the reply with `✅ Board saved — you can close this window` (Korean: `✅ 작업판 저장됨 — 이 창은 닫아도 됩니다`). When you see that line, it's safe to close the window. When Claude is waiting for your approval or choice, it ends with `✅ Board saved — answer the question above to continue` instead (Korean: `✅ 작업판 저장됨 — 위 질문에 답해 주시면 이어갈게요`) and never says the window can be closed. If Claude forgets, there are safety nets:
   - If files were changed but the board wasn't saved, Claude is sent back to save before the reply ends.
   - After 10 replies without a save, Claude is asked to save.
   - A window not yet connected to the board is asked to connect after its second reply (a window with only quick questions is marked "nothing to record").
4. **Auto complete** — when you've checked the result and say "done", "that's it" (Korean: "됐어", "끝", "완료"), the task moves to the `done/` folder and the reply ends with `✅ Moved "<task>" to done — start the next job after /clear (say "reopen" if it isn't)` (Korean: `✅ "작업명" 완료로 옮겼어요 — 다음 일은 /clear 후 시작하세요 (아니면 "다시 열어"라고 해 주세요)`). If that was a mistake, say "reopen" ("다시 열어").

Also:
- Tasks untouched for 7+ days are shown as "waiting". The files aren't changed; this is only how they're counted when shown.
- If the sync service creates conflict copies (two files with the same title), you get a ⚠️ notice. Ask Claude to merge them; it asks before deleting the leftover copy.

## Commands (only when needed)

| Command | What it does |
|---|---|
| `/board` (`/작업판`) | Shows active and waiting tasks with numbers. Say a number to continue that task. |
| `/handoff` (`/인계`) | Saves right now. Use it just before closing a window or switching PCs. |
| `/done` (`/작업완료`) | Marks the current task as done right now. |
| `/relay-board:setup` | First-time setup, or change settings (re-running keeps existing boards as they are) |

The English names and the Korean names do exactly the same thing. The command list shows them with a prefix, like `/relay-board:board`, but typing `/board` is enough.

## Token use

- **When a window opens**: one summary. Capped at 10 tasks and 8,000 characters (about 2,000 tokens or less). With only a few tasks it's a few hundred characters.
- **When you write**: a short notice (600 characters max) only if this task changed in another window. Otherwise zero.
- **When a reply ends**: the save check only compares files on your PC, so it uses no tokens.
- **When saving**: whatever Claude spends editing the note file (about one file edit).

## Inside the board

```text
board folder/
├── tasks/       active and waiting tasks (one task = one note file)
├── done/        finished tasks
└── 대시보드.md   Obsidian dashboard (no need to touch it)
```

The top of each note holds the task name, status, which PC changed it last and when, and one line each for "how far" and "next". Below that come a to-do list and a log. It's plain text (Markdown), so you can open and edit it yourself.

Per-PC settings live in `~/.relay-board/` (Windows: `C:\Users\<name>\.relay-board\`). This folder is not synced.

Note files sync to the cloud. Don't put passwords, API keys or other secrets in them.

## Permissions added by setup

So you don't get a confirmation prompt on every save, `/relay-board:setup` adds only these to the allow list in `~/.claude/settings.json`. It tells you in one line before adding them; if you say no, it skips this (and you'll be asked on each save).

- Read, edit and create files inside the board folder(s) and `~/.relay-board`
- Get the current time (Windows: both `Get-Date` and `date`; macOS/Linux `date`)
- Move task files — only moves out of the board's own `tasks/` and `done/` folders (no rule that lets it move any file). On Windows both a PowerShell and a Bash form are added.

On Windows that's 12 lines for one board, 19 for two. On macOS/Linux it's 9 lines for one board, 14 for two. Existing settings are not removed or changed.

## Troubleshooting

### Antivirus flags relay.ps1 as malware

**Symptom**: one day Claude in a new window no longer knows your active tasks, and the `✅ Board saved` line stops appearing. Or you see a popup like "Malware blocked — the file was identified as malicious and quarantined … scripts\relay.ps1".

**Cause**: the AI-based detection in some antivirus products gives a false positive on PowerShell scripts. On the author's PC, HP Wolf Security quarantined `scripts/relay.ps1`.

**Fix**:
1. Restore `relay.ps1` from the antivirus quarantine.
2. Add the plugin folder to the antivirus exclusions. It's usually under `C:\Users\<name>\.claude\plugins\`.
   - HP Wolf Security (Korean UI): `설정 → 멀웨어 차단 → 폴더 및 프로세스 제외 항목` — in English this is the malware-blocking settings' folder/process exclusions (exact wording may differ).
3. Restart VS Code.

The script only reads the board folder(s) and writes nothing but small state files in `~/.relay-board`. It makes no network connections and deletes nothing. You can read it yourself in `scripts/relay.ps1`.

### Nothing happens when a window opens

- The task summary at window start **goes to Claude only and isn't shown on screen.** To check it arrives, ask in a new window `Show me the relay-board message you got when this window opened`, or type `/board`.
- Check that you ran `/relay-board:setup`. Before setup, Claude only mentions setup in one line.
- Right after setup, type `/clear` or open a new window.
- If you just installed the plugin, restart VS Code.
- If you installed from a **zip downloaded from GitHub**, Windows may block the scripts as "downloaded from the internet". Run this once in PowerShell (use your own folder path), then restart VS Code:
  ```powershell
  Get-ChildItem -Recurse "C:\path\to\relay-board" | Unblock-File
  ```

### Tasks from another PC don't show up

- Check that both PCs use the same synced folder as the board.
- The sync service may still be downloading. Open a new window a bit later.

### Keep it out of scheduled runs
relay-board switches itself off in print-mode runs (`claude -p`), which is how most scheduled jobs call Claude. To switch it off anywhere else, set the environment variable `RELAY_BOARD_OFF=1` for that run.

### Uninstall

- VS Code: change `"relay-board@relay-board": true` to `false` in `settings.json`, or delete those lines.
- Terminal: `/plugin uninstall relay-board@relay-board`
- The board folder and `~/.relay-board` are not deleted automatically. Delete them yourself if you no longer need them. You can also remove the allow rules that setup added from `settings.json`.

## How it differs from similar tools

Several tools deal with handing off or remembering conversations (claude-handoff, cc-handoff, claude-remember, claude-mem, baton, claude-sync and others). Each takes a different approach, so pick what fits. relay-board is built around these choices:

- **No git needed.** One cloud-synced folder you already use is enough.
- **A board people can read.** One task is one note file, viewable in Obsidian or any text editor.
- **Korean-first.** Messages and commands (`/작업판`, `/인계`, `/작업완료`) are Korean. English works too (see below).
- **Separate work and personal boards.** It remembers which board each VS Code folder uses.
- **Nothing extra to install.** Built-in PowerShell on Windows, built-in sh on macOS.

## Language

Setup picks the language of the conversation (`lang=ko` or `lang=en` in `~/.relay-board/config.txt`). With `en`, Claude talks to you and writes task notes in English and uses the English save/done lines. Commands have English names too (`/board`, `/handoff`, `/done` — same as `/작업판`, `/인계`, `/작업완료`). The hook messages Claude receives stay Korean.

## Platforms

- **Windows**: verified (Windows 11, built-in PowerShell 5.1, VS Code extension)
- **macOS**: not verified (contributions welcome). The sh scripts for macOS are included and pass the same automated tests on Linux (WSL Ubuntu, sh/dash).

If you find a problem, please open an issue.

## License

[MIT](LICENSE)
