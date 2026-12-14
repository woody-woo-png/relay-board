#!/bin/sh
# relay-board hook script (macOS/Linux, POSIX sh). Usage: relay.sh <session-start|prompt|stop>
# What it does: reads the task board folder (markdown notes) and its own small state files under
# ~/.relay-board, and prints short text notices for Claude Code. It writes only those state files.
# No network access, no deletion, no changes to the task notes themselves.
# Hook JSON arrives on stdin. Behaviour mirrors scripts/relay.ps1 (same text, exit codes, state files).
# Hooks must never break the chat: always exit 0; only the two Stop blocking cases exit 2 (message on stderr).
# Tools: POSIX sh, awk, sed, grep, tr, wc, tail, head, mkdir, cat, date, uname, cksum. No bash, jq, python.
#
# Text handling: LC_ALL=C so every tool works on raw bytes (UTF-8 passes through untouched, no locale
# needed). Length limits count characters (UTF-8 code points), not bytes: the awk helpers below count
# bytes that are not UTF-8 continuation bytes (0x80-0xBF) and cut only on character boundaries. An awk
# that is itself UTF-8 aware under LC_ALL=C (detected at run time) uses its own length/substr instead.
LC_ALL=C
export LC_ALL

MAX_OUT=8000
MAX_ITEMS=10
MAX_FIELD=60
STALE_DAYS=7
NO_EDIT_LIMIT=10
NL='
'

# ---------- messages (lang=ko; add an en set here later). printf formats: %s placeholders only ----------
M_NO_CONFIG='[relay-board] 설정이 아직 없어요. 사용자에게 /relay-board:setup 을 실행하도록 안내하세요. (세션: %s)'
M_HEADER='[relay-board] PC: %s · 작업판: %s (bind: board=%s) · 세션: %s'
M_PATHS='설정: %s · 작업판 폴더: %s · 연결 파일: %s'
M_ACTIVE='진행 중 (최근순):'
M_NOACTIVE='진행 중인 작업이 없습니다.'
M_LINE='%s. %s | %s · %s | 다음: %s (tasks/%s)'
M_MORE='외 %s건 더 있음 (작업판 폴더에서 확인)'
M_WAITING='대기 %s건 (%s일 이상 손대지 않음 포함)'
M_CONFLICT='⚠️ 충돌 사본 의심: %s (같은 제목 "%s")'
M_BOUND='이 창의 작업: %s'
M_RULES='규칙: relay-board 스킬을 따르세요.'
# args: pc, session, folder, question, config path, folder, key list
M_ASK='[relay-board] PC: %s · 세션: %s\n이 폴더(%s)는 작업판이 정해지지 않았습니다. 사용자에게 "%s"라고 물어보세요.\n답을 받으면 %s 파일 끝에 `folder.%s=<작업판 키>` 한 줄을 추가하세요. 작업판 키: %s'
M_Q_JOIN='인가요, '
M_Q_END='인가요?'
M_CHANGED_HEAD='[relay-board] ⚠️ 이 작업이 다른 창에서 갱신됐습니다 — %s · %s'
M_CHANGED_PROG='어디까지: %s / 다음: %s'
M_CHANGED_TAIL='작업 파일(%s)을 읽고 최신 상태에서 이어가세요.'
M_DONE_ELSE='[relay-board] ⚠️ 이 작업이 다른 창에서 완료 처리됨 — %s. 작업 파일은 done/ 폴더에 있습니다. 사용자에게 알리고 이어갈지 물어보세요.'
M_STOP_UNBOUND='[relay-board] 이 창의 작업이 아직 작업판에 연결되지 않았습니다. 스킬 규칙대로 기존 작업 연결 / 새 작업 생성 / 기록 불필요(task=none) 중 하나를 처리하세요. 직전 답변이 사용자에게 질문(승인·선택)했다면 질문을 한 줄로 다시 쓰고 질문 대기용 표시를 쓰세요("닫아도 됩니다" 금지). (세션: %s)'
M_STOP_SAVE='[relay-board] 작업판 저장 필요: %s를 스킬 규칙대로 갱신한 뒤 답변 끝에 저장 표시를 붙이세요. 직전 답변이 사용자에게 질문(승인·선택)했다면 질문을 한 줄로 다시 쓰고 질문 대기용 표시를 쓰세요("닫아도 됩니다" 금지). (세션: %s)'
M_NO_BOARD='[relay-board] 작업판 "%s"의 폴더 경로(board.%s)가 설정에 없습니다. 사용자에게 /relay-board:setup 을 안내하세요.'
export M_ACTIVE M_NOACTIVE M_LINE M_MORE M_WAITING M_CONFLICT M_Q_JOIN M_Q_END

# byte sequences handed to awk via ENVIRON (awk -v would rewrite backslashes)
RB_KO=$(printf '\352\260\200')     # one Hangul syllable: probes whether awk counts characters itself
RB_BOM=$(printf '\357\273\277')
RB_ELL=$(printf '\342\200\246')    # ellipsis appended to cut fields
export RB_KO RB_BOM RB_ELL

# ---------- awk library (prepended to every awk program) ----------
AWKLIB='
BEGIN {
  MAXF = '"$MAX_FIELD"'; MAXOUT = '"$MAX_OUT"'; MAXI = '"$MAX_ITEMS"'; STALE = '"$STALE_DAYS"'
  UTF = (length(ENVIRON["RB_KO"]) == 1)
  CONT = ""
  if (!UTF) for (ci = 128; ci < 192; ci++) CONT = CONT sprintf("%c", ci)
  BOM = ENVIRON["RB_BOM"]; ELL = ENVIRON["RB_ELL"]
}
function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
function ulen(s,   i, n, L) {
  if (UTF) return length(s)
  n = 0; L = length(s)
  for (i = 1; i <= L; i++) if (!index(CONT, substr(s, i, 1))) n++
  return n
}
function usub(s, n,   i, c, L) {
  if (UTF) return substr(s, 1, n)
  c = 0; L = length(s)
  for (i = 1; i <= L; i++) if (!index(CONT, substr(s, i, 1))) { c++; if (c > n) return substr(s, 1, i - 1) }
  return s
}
function lim(s) { if (ulen(s) > MAXF) return usub(s, MAXF) ELL; return s }
function dropbom(s) { while (BOM != "" && substr(s, 1, length(BOM)) == BOM) s = substr(s, length(BOM) + 1); return s }
function fmtwhen(u) {
  if (u ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]/)
    return substr(u, 6, 2) "/" substr(u, 9, 2) " " substr(u, 12, 5)
  return u
}
# frontmatter: fm_reset(), then fm_feed(line) per line; FMS == 2 means valid. Keys lower-cased.
function fm_reset() { split("", FMV); FMS = 0 }
function fm_conv(v,   i) {
  v = trim(v)
  if (length(v) >= 2 && substr(v, 1, 1) == "\"" && substr(v, length(v), 1) == "\"") {
    v = substr(v, 2, length(v) - 2); gsub(/\\"/, "\"", v); return v
  }
  i = index(v, " #"); if (i) v = trim(substr(v, 1, i - 1))
  return v
}
function fm_feed(l,   i) {
  sub(/\r$/, "", l)
  if (FMS == 0) { FMS = (trim(dropbom(l)) == "---") ? 1 : -1; return }
  if (FMS != 1) return
  if (trim(l) == "---") { FMS = 2; return }
  i = index(l, ":"); if (i < 2) return
  FMV[tolower(trim(substr(l, 1, i - 1)))] = fm_conv(substr(l, i + 1))
}
# civil date <-> day number (proleptic Gregorian)
function d2n(y, m, d,   era, yoe, doy, doe) {
  y -= (m <= 2); era = int(y / 400); yoe = y - era * 400
  doy = int((153 * (m > 2 ? m - 3 : m + 9) + 2) / 5) + d - 1
  doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
  return era * 146097 + doe - 719468
}
function n2d(z,   era, doe, yoe, y, doy, mp, d, m) {
  z += 719468; if (z < 0) return ""
  era = int(z / 146097); doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
  y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
  mp = int((5 * doy + 2) / 153); d = doy - int((153 * mp + 2) / 5) + 1
  m = (mp < 10) ? mp + 3 : mp - 9; y += (m <= 2)
  if (y < 1 || y > 9999) return ""
  return sprintf("%04d-%02d-%02d", y, m, d)
}
# "now" (yyyy-MM-ddTHH:mm, strict like ParseExact) minus <days>; "" when now is not valid
function cutoff(now, days,   y, m, d, dim, r) {
  if (now !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]$/) return ""
  y = substr(now, 1, 4) + 0; m = substr(now, 6, 2) + 0; d = substr(now, 9, 2) + 0
  if (y < 1 || m < 1 || m > 12 || d < 1 || substr(now, 12, 2) + 0 > 23 || substr(now, 15, 2) + 0 > 59) return ""
  dim = substr("312831303130313130313031", 2 * m - 1, 2) + 0
  if (m == 2 && ((y % 4 == 0 && y % 100 != 0) || y % 400 == 0)) dim = 29
  if (d > dim) return ""
  r = n2d(d2n(y, m, d) - days); if (r == "") return ""
  return r substr(now, 11)
}
'

# config.txt -> "key=value" lines (comments, blank and malformed lines dropped, both sides trimmed)
AWK_CONFIG='{
  sub(/\r$/, ""); l = trim(dropbom($0))
  while (length(l) >= length(BOM) && BOM != "" && substr(l, length(l) - length(BOM) + 1) == BOM) l = trim(substr(l, 1, length(l) - length(BOM)))
  if (l == "" || substr(l, 1, 1) == "#") next
  i = index(l, "="); if (i < 2) next
  print trim(substr(l, 1, i - 1)) "=" trim(substr(l, i + 1))
}'

# config lines + ENVIRON CW -> board key of the longest matching folder.* (case-sensitive, "/" boundary)
AWK_RESOLVE='
function ntrim(p) { while (length(p) > 0 && substr(p, length(p), 1) == "/") p = substr(p, 1, length(p) - 1); return p }
{ i = index($0, "="); if (i < 2) next; k = substr($0, 1, i - 1)
  if (substr(k, 1, 7) != "folder.") next
  if (!(k in val)) ord[++n] = k
  val[k] = substr($0, i + 1) }
END {
  cw = ntrim(ENVIRON["CW"]); bl = -1; best = ""
  for (j = 1; j <= n; j++) {
    f = ntrim(substr(ord[j], 8)); if (f == "") continue
    if (cw == f || substr(cw, 1, length(f) + 1) == f "/") if (length(f) > bl) { bl = length(f); best = val[ord[j]] }
  }
  printf "%s", best
}'

# config lines -> question line, newline, key list, "|"
AWK_ASK='
{ i = index($0, "="); if (i < 2) next; k = substr($0, 1, i - 1); v = substr($0, i + 1)
  lk = tolower(k); if (substr(lk, 1, 6) == "label.") lab[lk] = v
  if (substr(k, 1, 6) == "board.") keys[++n] = substr(k, 7) }
END {
  for (j = 1; j <= n; j++) { lb = lab["label." tolower(keys[j])]; labels[j] = (lb != "") ? lb : keys[j] }
  q = ""
  if (n >= 2) { for (j = 1; j < n; j++) q = q labels[j] ENVIRON["M_Q_JOIN"]; q = q labels[n] ENVIRON["M_Q_END"] }
  else { q = ((n == 1) ? labels[1] : "") ENVIRON["M_Q_END"] }
  kl = ""
  for (j = 1; j <= n; j++) {
    for (x = 1; x <= n; x++) if (keys[x] == keys[j]) break
    kl = kl ((j > 1) ? ", " : "") keys[j] "=" labels[x]
  }
  printf "%s\n%s|", q, kl
}'

# task files (operands) -> progress list, waiting count, conflict warnings. ENVIRON RB_CUT = stale cutoff.
AWK_TASKS='
function fin() {
  if (FMS == 2 && FMV["title"] != "") {
    n++; TF[n] = fname; TT[n] = FMV["title"]; TS[n] = FMV["status"]; TP[n] = FMV["pc"]
    TU[n] = FMV["updated"] ""; TN[n] = FMV["next"]; TG[n] = FMV["progress"]
  }
  open = 0
}
FNR == 1 { if (open) fin(); fm_reset(); fname = FILENAME; sub(/.*\//, "", fname); open = 1 }
{ fm_feed($0) }
END {
  if (open) fin()
  cut = ENVIRON["RB_CUT"] ""
  nact = 0; wt = 0
  for (i = 1; i <= n; i++) {
    st = tolower(TS[i]); u = TU[i]
    if (st == "waiting") wt++
    else if (st == "active") { if (cut != "" && u != "" && u <= cut) wt++; else A[++nact] = i }
  }
  for (i = 2; i <= nact; i++) { x = A[i]; j = i - 1; while (j >= 1 && TU[A[j]] < TU[x]) { A[j + 1] = A[j]; j-- } A[j + 1] = x }
  if (nact > 0) {
    print ENVIRON["M_ACTIVE"]
    for (k = 1; k <= nact && k <= MAXI; k++) {
      i = A[k]; nx = lim(TN[i]); if (nx == "") nx = lim(TG[i])
      print sprintf(ENVIRON["M_LINE"], k, lim(TT[i]), TP[i], fmtwhen(TU[i]), nx, TF[i])
    }
    if (nact > MAXI) print sprintf(ENVIRON["M_MORE"], nact - MAXI)
  } else print ENVIRON["M_NOACTIVE"]
  if (wt > 0) print sprintf(ENVIRON["M_WAITING"], wt, STALE)
  # conflict copies: same title (case-insensitive, like the PowerShell hashtable) in 2+ files
  for (i = 1; i <= n; i++) {
    key = tolower(TT[i])
    if (!(key in GC)) { GK[++ng] = key; GT[key] = TT[i]; GC[key] = 0 }
    GC[key]++; GF[key, GC[key]] = TF[i]
  }
  for (i = 2; i <= ng; i++) { x = GK[i]; j = i - 1; while (j >= 1 && GK[j] > x) { GK[j + 1] = GK[j]; j-- } GK[j + 1] = x }
  for (g = 1; g <= ng; g++) {
    key = GK[g]; if (GC[key] < 2) continue
    m = GC[key]
    for (i = 1; i <= m; i++) NM[i] = GF[key, i]
    for (i = 2; i <= m; i++) { x = NM[i]; j = i - 1; while (j >= 1 && tolower(NM[j]) > tolower(x)) { NM[j + 1] = NM[j]; j-- } NM[j + 1] = x }
    names = ""; for (i = 1; i <= m; i++) names = names ((i > 1) ? ", " : "") "tasks/" NM[i]
    print sprintf(ENVIRON["M_CONFLICT"], names, lim(GT[key]))
  }
}'

# ---------- shared functions ----------
add_out() { printf '%s\n' "$1"; }    # stdout is piped through cap_out (8000-character limit)
cap_out() { awk "$AWKLIB"'{ t = t $0 "\n" } END { if (ulen(t) > MAXOUT) t = usub(t, MAXOUT - 1) "\n"; printf "%s", t }'; }
err_out() { printf '%s\n' "$1" >&2; }

lc() { printf '%s' "$1" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'; }
# case-insensitive equality (PowerShell -eq)
ieq() { [ "$1" = "$2" ] && return 0; [ "$(lc "$1")" = "$(lc "$2")" ]; }
lim() { S=$1 awk "$AWKLIB"'BEGIN { printf "%s", lim(ENVIRON["S"]) }'; }
fmt_when() { S=$1 awk "$AWKLIB"'BEGIN { printf "%s", fmtwhen(ENVIRON["S"]) }'; }
first8() { S=$1 awk "$AWKLIB"'BEGIN { printf "%s", usub(ENVIRON["S"], 8) }'; }
pjoin() {
  case $1 in
    '') printf '%s' "$2" ;;
    */) printf '%s%s' "$1" "$2" ;;
    *) printf '%s/%s' "$1" "$2" ;;
  esac
}
# awk treats an operand like "a=b" as an assignment: keep relative paths unambiguous
awk_operand() { case $1 in /*) printf '%s' "$1" ;; *) printf './%s' "$1" ;; esac; }
can_read() { [ -f "$1" ] && [ -r "$1" ]; }
# write text (no trailing newline added, UTF-8 bytes as given, no BOM); creates the parent folder
write_text() {
  case $1 in */*) mkdir -p "${1%/*}" 2>/dev/null ;; esac
  { printf '%s' "$2" > "$1"; } 2>/dev/null
}

relay_home() {
  if [ -n "$RELAY_HOME" ]; then printf '%s' "$RELAY_HOME"; else pjoin "$HOME" .relay-board; fi
}

# single place that touches hook-input field names. Values: JSON string unescaped (\" \\ \/ \n \t \uXXXX).
json_str() {
  printf '%s\n' "$RAW" | sed -n -E 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p' | head -n 1 |
    awk "$AWKLIB"'
function hexv(h,   i, v, c) { v = 0; h = tolower(h); for (i = 1; i <= 4; i++) { c = index("0123456789abcdef", substr(h, i, 1)); if (!c) return -1; v = v * 16 + c - 1 } return v }
function enc(cp) {
  if (UTF || cp < 128) return sprintf("%c", cp)
  if (cp < 2048) return sprintf("%c%c", 192 + int(cp / 64), 128 + cp % 64)
  if (cp < 65536) return sprintf("%c%c%c", 224 + int(cp / 4096), 128 + int(cp / 64) % 64, 128 + cp % 64)
  return sprintf("%c%c%c%c", 240 + int(cp / 262144), 128 + int(cp / 4096) % 64, 128 + int(cp / 64) % 64, 128 + cp % 64)
}
{ s = $0; o = ""; L = length(s)
  for (i = 1; i <= L; i++) {
    c = substr(s, i, 1)
    if (c != "\\" || i == L) { o = o c; continue }
    e = substr(s, ++i, 1)
    if (e == "n") o = o "\n"; else if (e == "t") o = o "\t"; else if (e == "r") o = o "\r"
    else if (e == "b") o = o "\b"; else if (e == "f") o = o "\f"
    else if (e == "u") {
      cp = hexv(substr(s, i + 1, 4))
      if (cp < 0) { o = o "\\u"; continue }
      i += 4
      if (cp >= 55296 && cp < 56320 && substr(s, i + 1, 2) == "\\u") {
        lo = hexv(substr(s, i + 3, 4))
        if (lo >= 56320 && lo < 57344) { cp = 65536 + (cp - 55296) * 1024 + (lo - 56320); i += 6 }
      }
      o = o enc(cp)
    } else o = o e
  }
  printf "%s", o }'
}
read_hook_input() {
  RAW=$(cat 2>/dev/null | tr '\r\n' '  ')
  IN_SID=$(json_str session_id)
  # session id becomes part of file names: anything unexpected is treated as unknown
  case $IN_SID in ''|*[!A-Za-z0-9_-]*) IN_SID=unknown ;; esac
  [ ${#IN_SID} -le 100 ] || IN_SID=unknown
  IN_CWD=$(json_str cwd); [ -n "$IN_CWD" ] || IN_CWD=$(pwd)
  IN_TP=$(json_str transcript_path)
  IN_ACTIVE=false
  if printf '%s\n' "$RAW" | grep -q '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then IN_ACTIVE=true; fi
}

# sets CFGFILE, CFG (normalized lines); fails when config.txt is missing or unreadable
load_config() {
  CFGFILE=$(pjoin "$RH" config.txt)
  can_read "$CFGFILE" || return 1
  CFG=$(awk "$AWKLIB$AWK_CONFIG" "$(awk_operand "$CFGFILE")" 2>/dev/null) || return 1
}
# case-insensitive key lookup, last one wins (PowerShell hashtable)
cfg_get() {
  printf '%s\n' "$CFG" | K=$1 awk '
    BEGIN { k = tolower(ENVIRON["K"]) }
    { i = index($0, "="); if (i > 1 && tolower(substr($0, 1, i - 1)) == k) v = substr($0, i + 1) }
    END { printf "%s", v }'
}

# frontmatter of one file -> FM ("key<TAB>value" lines); fails when missing/unreadable/no frontmatter
fm_load() {
  FM=
  can_read "$1" || return 1
  FM=$(awk "$AWKLIB"'BEGIN { fm_reset() } { fm_feed($0) } END { if (FMS != 2) exit 1; for (k in FMV) print k "\t" FMV[k] }' "$(awk_operand "$1")" 2>/dev/null) || return 1
}
fm_val() {
  printf '%s\n' "$FM" | K=$1 awk '{ i = index($0, "\t"); if (i > 1 && substr($0, 1, i - 1) == ENVIRON["K"]) v = substr($0, i + 1) } END { printf "%s", v }'
}

# bind task= value: must stay inside the board (no "..", no absolute path), otherwise "none"
safe_rel() {
  case $1 in
    *..*|/*|\\*|[A-Za-z]:*) printf none ;;
    *) printf '%s' "$1" ;;
  esac
}
# bind file -> B_KEY B_REL B_PATH B_RELP B_TASK; fails when missing/unreadable/empty
load_bind() {
  B_KEY=; B_REL=; B_PATH=; B_RELP=; B_TASK=
  can_read "$1" && [ -s "$1" ] || return 1
  bx=$(awk "$AWKLIB"'{ sub(/\r$/, ""); if (substr($0, 1, 6) == "board=") k = trim(substr($0, 7)); else if (substr($0, 1, 5) == "task=") r = trim(substr($0, 6)) } END { printf "%s\n%s\n", k, r }' "$(awk_operand "$1")" 2>/dev/null)
  B_KEY=${bx%%"$NL"*}
  B_REL=${bx#*"$NL"}
  [ "$B_REL" = "$bx" ] && B_REL=
  [ -n "$B_REL" ] && B_REL=$(safe_rel "$B_REL")
  [ -n "$B_KEY" ] && B_PATH=$(cfg_get "board.$B_KEY")
  B_RELP=$(printf '%s' "$B_REL" | tr '\\' '/')
  if [ -n "$B_PATH" ] && [ -n "$B_REL" ] && ! ieq "$B_REL" none; then B_TASK=$(pjoin "$B_PATH" "$B_RELP"); fi
  return 0
}

# ---------- session-start ----------
do_session_start() {
  read_hook_input
  RH=$(relay_home)
  if ! load_config; then add_out "$(printf "$M_NO_CONFIG" "$IN_SID")"; return; fi
  pc=$(cfg_get pc); [ -n "$pc" ] || pc=$(uname -n 2>/dev/null)
  sid=$IN_SID

  key=$(printf '%s\n' "$CFG" | CW=$IN_CWD awk "$AWKLIB$AWK_RESOLVE")
  [ -n "$key" ] || key=$(cfg_get default)
  if [ -z "$key" ] || ieq "$key" ask; then
    qk=$(printf '%s\n' "$CFG" | awk "$AWKLIB$AWK_ASK"); qk=${qk%|}
    add_out "$(printf "$M_ASK" "$pc" "$sid" "$IN_CWD" "${qk%%"$NL"*}" "$CFGFILE" "$IN_CWD" "${qk#*"$NL"}")"
    return
  fi
  label=$(cfg_get "label.$key"); [ -n "$label" ] || label=$key
  bpath=$(cfg_get "board.$key")
  if [ -z "$bpath" ]; then add_out "$(printf "$M_NO_BOARD" "$key" "$key")"; return; fi

  bindf="$(pjoin "$RH" sessions)/$sid.bind"
  add_out "$(printf "$M_HEADER" "$pc" "$label" "$key" "$sid")"
  add_out "$(printf "$M_PATHS" "$CFGFILE" "$bpath" "$bindf")"

  # this window's bound task (resume/compact)
  if can_read "$bindf" && [ -s "$bindf" ]; then
    rels=$(awk "$AWKLIB"'{ sub(/\r$/, ""); if (substr($0, 1, 5) == "task=") print trim(substr($0, 6)) }' "$(awk_operand "$bindf")" 2>/dev/null)
    set -f; oifs=$IFS; IFS=$NL
    for rel in $rels; do
      IFS=$oifs
      rel=$(safe_rel "$rel")
      ieq "$rel" none && continue
      title=
      if fm_load "$(pjoin "$bpath" "$(printf '%s' "$rel" | tr '\\' '/')")"; then title=$(fm_val title); fi
      [ -n "$title" ] || title=$rel
      add_out "$(printf "$M_BOUND" "$(lim "$title")")"
    done
    IFS=$oifs; set +f
  fi

  # tasks
  tdir=$(pjoin "$bpath" tasks)
  set --
  if [ -d "$tdir" ]; then
    for f in "$tdir"/*.md; do
      can_read "$f" || continue
      case $f in /*) ;; *) f="./$f" ;; esac
      set -- "$@" "$f"
    done
  fi
  now=$RELAY_NOW
  [ -n "$now" ] || now=$(date '+%Y-%m-%dT%H:%M')
  RB_CUT=$(N=$now awk "$AWKLIB"'BEGIN { printf "%s", cutoff(ENVIRON["N"], STALE) }')
  export RB_CUT
  tl=$(awk "$AWKLIB$AWK_TASKS" "$@" < /dev/null 2>/dev/null)
  [ -n "$tl" ] && add_out "$tl"

  add_out "$M_RULES"
}

# ---------- prompt: notice when the bound task changed in another window ----------
do_prompt() {
  read_hook_input
  RH=$(relay_home)
  load_config || return
  sdir=$(pjoin "$RH" sessions)
  sid=$IN_SID
  bindf="$sdir/$sid.bind"
  [ -e "$bindf" ] || return
  load_bind "$bindf" || return
  if [ -z "$B_REL" ] || ieq "$B_REL" none || [ -z "$B_PATH" ]; then return; fi
  seenf="$sdir/$sid.seen"
  has_seen=0; seen=
  if [ -e "$seenf" ] && can_read "$seenf"; then
    has_seen=1
    seen=$(awk "$AWKLIB"'{ t = t ((NR > 1) ? "\n" : "") $0 } END { printf "%s", trim(dropbom(t)) }' "$(awk_operand "$seenf")" 2>/dev/null)
  fi

  if [ ! -e "$B_TASK" ]; then
    donep=$(pjoin "$(pjoin "$B_PATH" done)" "${B_RELP##*/}")
    if [ -e "$donep" ] && { [ $has_seen = 0 ] || ! ieq "$seen" done; }; then
      add_out "$(printf "$M_DONE_ELSE" "$B_REL")"
      write_text "$seenf" done
    fi
    return
  fi
  fm_load "$B_TASK" || return
  upd=$(fm_val updated)
  [ -n "$upd" ] || return
  if [ $has_seen = 1 ] && ieq "$upd" "$seen"; then return; fi
  # no .seen yet = first prompt of this window: remember silently (session-start already showed the state)
  if [ $has_seen = 1 ] && ! ieq "$(fm_val by_session)" "$(first8 "$sid")"; then
    add_out "$(printf "$M_CHANGED_HEAD" "$(fm_val pc)" "$(fmt_when "$upd")")"
    add_out "$(printf "$M_CHANGED_PROG" "$(lim "$(fm_val progress)")" "$(lim "$(fm_val next)")")"
    add_out "$(printf "$M_CHANGED_TAIL" "$B_REL")"
  fi
  write_text "$seenf" "$upd"
}

# ---------- stop: make sure the board gets saved ----------
BLOCK=42   # internal: the stop subshell exits with this only after printing a blocking message
read_state() {
  S_TURNS=; S_SAVED=; S_OFFSET=; S_MODE=; S_HAS_OFFSET=0
  can_read "$1" || return 0
  sx=$(awk "$AWKLIB"'{ sub(/\r$/, ""); i = index($0, "="); if (i > 1) { k = tolower(trim(substr($0, 1, i - 1))); S[k] = trim(substr($0, i + 1)); H[k] = 1 } }
    END { printf "%s\n%s\n%s\n%s\n%s\n", S["turns"], S["saved"], S["offset"], S["mode"], (("offset" in H) ? 1 : 0) }' "$(awk_operand "$1")" 2>/dev/null)
  { IFS= read -r S_TURNS; IFS= read -r S_SAVED; IFS= read -r S_OFFSET; IFS= read -r S_MODE; IFS= read -r S_HAS_OFFSET; } <<EOF
$sx
EOF
  [ "$S_HAS_OFFSET" = 1 ] || S_HAS_OFFSET=0
}
save_state() {
  st=
  [ -n "$S_TURNS" ] && st="${st}turns=$S_TURNS$NL"
  [ -n "$S_SAVED" ] && st="${st}saved=$S_SAVED$NL"
  [ -n "$S_OFFSET" ] && st="${st}offset=$S_OFFSET$NL"
  [ -n "$S_MODE" ] && st="${st}mode=$S_MODE$NL"
  [ -n "$st" ] || st=$NL
  write_text "$STATEF" "$st"
}
is_uint() { case $1 in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac; }
# bytes after the stored offset (or the last 64KB) contain an edit tool call? sets S_OFFSET to the size
scan_edits() {
  [ -n "$IN_TP" ] && [ -e "$IN_TP" ] || return 1
  can_read "$IN_TP" || return 1
  size=$(wc -c < "$IN_TP" 2>/dev/null | tr -d ' \t')
  is_uint "$size" || return 1
  start=0
  if [ "$S_HAS_OFFSET" = 1 ]; then
    if is_uint "$S_OFFSET" && [ ${#S_OFFSET} -le 18 ] && [ "$S_OFFSET" -le "$size" ]; then start=$S_OFFSET; fi
  else
    start=$((size - 65536)); [ $start -lt 0 ] && start=0
  fi
  len=$((size - start)); found=1
  if [ $len -gt 0 ]; then
    if tail -c "+$((start + 1))" "$IN_TP" 2>/dev/null | head -c "$len" 2>/dev/null |
      grep -Eiq '"name"[[:space:]]*:[[:space:]]*"(Edit|Write|NotebookEdit|MultiEdit)"'; then found=0; fi
  fi
  S_OFFSET=$size
  return $found
}
do_stop() {
  read_hook_input
  [ "$IN_ACTIVE" = true ] && return 0
  RH=$(relay_home)
  load_config || return 0
  sdir=$(pjoin "$RH" sessions)
  sid=$IN_SID
  STATEF="$sdir/$sid.state"
  read_state "$STATEF"
  turns=0
  if is_uint "$S_TURNS"; then
    [ ${#S_TURNS} -gt 9 ] && return 0    # PowerShell [int] overflow -> exception -> exit 0
    turns=$((S_TURNS + 0))
  fi

  if ! load_bind "$sdir/$sid.bind"; then
    ieq "$S_MODE" bound && turns=0
    S_MODE=unbound
    turns=$((turns + 1))
    if [ $turns -ge 2 ]; then
      S_TURNS=0; save_state || return 0
      err_out "$(printf "$M_STOP_UNBOUND" "$sid")"
      return $BLOCK
    fi
    S_TURNS=$turns; save_state
    return 0
  fi
  if ieq "$B_REL" none || [ -z "$B_TASK" ]; then return 0; fi
  [ -e "$B_TASK" ] || return 0    # moved to done/ (or gone)
  fm_load "$B_TASK" || return 0
  # saved = file content changed since the last recognised save AND written by this window
  # (content checksum "crc-size", not the minute-precision `updated`, so two saves in one minute both count)
  hash=$(cksum < "$B_TASK" 2>/dev/null | awk '{ if (NF >= 2) printf "%s-%s", $1, $2 }')
  if [ -n "$hash" ] && [ "$hash" != "$S_SAVED" ] && ieq "$(fm_val by_session)" "$(first8 "$sid")"; then
    S_SAVED=$hash; S_TURNS=0
    scan_edits
    save_state
    return 0
  fi
  ieq "$S_MODE" unbound && turns=0
  S_MODE=bound
  turns=$((turns + 1))
  scan_edits; edited=$?
  if [ $edited -eq 0 ] || [ $turns -ge $NO_EDIT_LIMIT ]; then
    S_TURNS=0; save_state || return 0
    err_out "$(printf "$M_STOP_SAVE" "$B_TASK" "$sid")"
    return $BLOCK
  fi
  S_TURNS=$turns; save_state
  return 0
}

# ---------- dispatch ----------
# Off for scheduled/print-mode runs (claude -p sets entrypoint sdk-cli) and when RELAY_BOARD_OFF=1.
if [ "${RELAY_BOARD_OFF:-}" = 1 ] || [ "${CLAUDE_CODE_ENTRYPOINT:-}" = sdk-cli ]; then exit 0; fi
# Each event runs in a subshell: even a fatal shell error cannot leak a non-zero exit code.
# session-start/prompt stream their lines through cap_out, so partial output still reaches Claude.
case $1 in
  session-start) ( do_session_start ) | cap_out ;;
  prompt) ( do_prompt ) | cap_out ;;
  stop)
    ( do_stop; exit $? )
    [ $? -eq $BLOCK ] && exit 2
    ;;
esac
exit 0
