---
description: Save the current task to the board now (English alias of /인계)
---
Follow the relay-board skill (load it with the Skill tool if it isn't loaded yet). The user wants the board saved right now — usually before closing this window or moving to another PC.

1. This window has a bound task → save it now (skill section 4), even if little changed. Make `progress` and `next` specific enough that another PC can continue from them alone (name the files and the concrete next action).
2. Bound to `task=none` or not bound, but there is work in this conversation worth continuing → create a task for it (skill 3-4), fill `progress`/`next` from the conversation, bind it.
3. Nothing in this conversation worth recording → say so in one line; don't create an empty task.
4. End with exactly the save line (`✅ 작업판 저장됨 — 이 창은 닫아도 됩니다`, or the `lang=en` line). If a question to the user is still open, write it into `next` (e.g. `"승인 대기: …"`) so another window asks it again, and say so in one line above the save line. Nothing else beyond what was needed.
