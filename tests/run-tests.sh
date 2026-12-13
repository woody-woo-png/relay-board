#!/bin/sh
# POSIX sh port of tests/run-tests.ps1 for scripts/relay.sh (same case names, same expectations).
# Run:  sh tests/run-tests.sh      (or: dash tests/run-tests.sh)
# RELAY_SH picks the shell that runs relay.sh (default: sh), e.g. RELAY_SH=dash or RELAY_SH='bash --posix'.
# Fixtures live in tests/tmp (git-ignored). All fixture data is fictional.
LC_ALL=C; export LC_ALL
unset RELAY_NOW RELAY_HOME
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
RELAY="$REPO/scripts/relay.sh"
RELAY_SH=${RELAY_SH:-sh}
TMP_ROOT="$HERE/tmp"
PASS=0
FAIL=0
FAILED=
NL='
'

# ---------- assertion helpers ----------
fail_case() {
  FAIL=$((FAIL + 1))
  case " $FAILED " in *" $1 "*) ;; *) FAILED="$FAILED $1" ;; esac
  printf 'FAIL [%s] %s\n' "$1" "$2"
}
pass_case() { PASS=$((PASS + 1)); }
assert_contains() {
  case $2 in *"$3"*) pass_case ;; *) fail_case "$1" "missing '$3' ($4)" ;; esac
}
assert_not_contains() {
  case $2 in *"$3"*) fail_case "$1" "unexpected '$3' ($4)" ;; *) pass_case ;; esac
}
assert_exit() {
  if [ "$2" = "$3" ]; then pass_case; else fail_case "$1" "exit $2 != $3"; fi
}
# usage: [ condition ]; assert_true "$c" $? "label"
assert_true() {
  if [ "$2" -eq 0 ]; then pass_case; else fail_case "$1" "$3"; fi
}
# characters (UTF-8 code points) in $1: count bytes that are not continuation bytes
char_len() { printf '%s' "$1" | tr -d '\200-\277' | wc -c | tr -d ' '; }
trimmed_empty() { [ -z "$(printf '%s' "$1" | tr -d ' \t\r\n')" ]; }

# ---------- fixture helpers ----------
new_case() {
  CASE_ROOT="$TMP_ROOT/$1"
  rm -rf "$CASE_ROOT"
  mkdir -p "$CASE_ROOT/home"
}
write_file() {
  mkdir -p "$(dirname "$1")"
  printf '%s' "$2" > "$1"
}
# new_task <board> <file> <title> <status> <pc> <updated> <next> [rawNext]
new_task() {
  if [ -n "$8" ]; then nx=$8; else nx="\"$7\""; fi
  write_file "$1/tasks/$2" "---${NL}title: \"$3\"${NL}status: $4${NL}pc: \"$5\"${NL}updated: $6${NL}by_session: 1a2b3c4d${NL}folder: \"C:\\fake\\dir\"${NL}progress: \"p\"${NL}next: $nx${NL}---${NL}## 상세${NL}"
}
# invoke_relay <root> <event> <json> [now]  -> R_OUT, R_ERR, R_CODE
invoke_relay() {
  if [ -n "$4" ]; then
    printf '%s' "$3" | RELAY_HOME="$1/home" RELAY_NOW="$4" $RELAY_SH "$RELAY" "$2" > "$1/.out" 2> "$1/.err"
  else
    printf '%s' "$3" | RELAY_HOME="$1/home" $RELAY_SH "$RELAY" "$2" > "$1/.out" 2> "$1/.err"
  fi
  R_CODE=$?
  R_OUT=$(cat "$1/.out"; printf x); R_OUT=${R_OUT%x}
  R_ERR=$(cat "$1/.err"; printf x); R_ERR=${R_ERR%x}
}
json_esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
json() { printf '{"session_id":"%s","cwd":"%s","source":"startup"}' "$1" "$(json_esc "$2")"; }

# ---------- cases ----------
T1_no_config() {
  c=T1_no_config; new_case $c; root=$CASE_ROOT
  invoke_relay "$root" session-start "$(json sid1 /a)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '/relay-board:setup' 'setup hint'
  assert_contains $c "$R_OUT" '세션: sid1' 'session id in no-config message'
  assert_exit $c $R_CODE 0
}

T2_summary() {
  c=T2_summary; new_case $c; root=$CASE_ROOT
  board="$root/board/relay-board"
  write_file "$root/home/config.txt" "pc=집 노트북${NL}lang=ko${NL}default=work${NL}board.work=$board${NL}label.work=업무${NL}"
  new_task "$board" 2026-12-13-b.md '둘째 작업' active '회사 노트북' 2026-12-12T18:05 '대표님 피드백 반영'
  new_task "$board" 2026-12-13-a.md '첫째 작업' active '집 노트북' 2026-12-13T10:00 '초안 검토'
  new_task "$board" 2026-12-10-c.md '셋째 작업' active '집 노트북' 2026-12-10T09:00 '자료 정리'
  new_task "$board" 2026-12-04-old.md '오래된 작업' active '집 노트북' 2026-12-04T09:00 '예전 일'
  new_task "$board" 2026-12-01-w.md '대기 작업' waiting '집 노트북' 2026-12-11T09:00 '답변 기다림'
  sid=1a2b3c4d-1111-2222-3333-444455556666
  invoke_relay "$root" session-start "$(json $sid /x)" 2026-12-13T15:00
  echo "----- T2 sample output -----"; printf '%s' "$R_OUT"; echo "----------------------------"
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '진행 중' 'header'
  rest=${R_OUT#*첫째 작업}
  [ "$rest" != "$R_OUT" ] && case $rest in *'둘째 작업'*'셋째 작업'*) true ;; *) false ;; esac
  assert_true $c $? 'order 12/13 -> 12/12 -> 12/10'
  case $R_OUT in *'둘째 작업'*'첫째 작업'*) fail_case $c 'order: second before first' ;; esac
  assert_contains $c "$R_OUT" '대기 2건' 'waiting count'
  assert_not_contains $c "$R_OUT" '오래된 작업' 'stale active not in progress list'
  assert_contains $c "$R_OUT" '회사 노트북' 'pc'
  assert_contains $c "$R_OUT" '대표님 피드백 반영' 'next'
  assert_contains $c "$R_OUT" "$sid" 'full session id'
  assert_contains $c "$R_OUT" '12/12 18:05' 'date format'
  assert_contains $c "$R_OUT" '작업판: 업무' 'board label'
  assert_contains $c "$R_OUT" '(bind: board=work)' 'board key shown for the bind line'
  assert_contains $c "$R_OUT" 'PC: 집 노트북' 'pc name'
  assert_contains $c "$R_OUT" 'relay-board 스킬을 따르세요' 'rules line'
}

# Mac/Linux: folder.* paths match case-sensitively on '/' boundaries (Windows: case-insensitive, \ or /).
T3_board_resolve() {
  c=T3_board_resolve; new_case $c; root=$CASE_ROOT
  bw="$root/bw"; bp="$root/bp"
  mkdir -p "$bw" "$bp"
  write_file "$root/home/config.txt" "pc=집 노트북${NL}default=ask${NL}board.work=$bw${NL}board.personal=$bp${NL}label.work=업무${NL}label.personal=개인${NL}folder.$root/A=personal${NL}folder.$root/A/B/=work${NL}"
  invoke_relay "$root" session-start "$(json sidx "$root/A/B/c")" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '작업판: 업무' 'longest prefix, trailing slash ignored'
  invoke_relay "$root" session-start "$(json sidx2 "$root/A/")" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '작업판: 개인' 'exact folder with trailing slash'
  invoke_relay "$root" session-start "$(json sidx3 "$root/AB")" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '업무인가요, 개인인가요' 'no match across a name boundary'
  invoke_relay "$root" session-start "$(json sidx4 "$root/a/b/c")" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '업무인가요, 개인인가요' 'case-sensitive on Mac/Linux'
  invoke_relay "$root" session-start "$(json sidy /D/X)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '업무인가요, 개인인가요' 'ask question'
  assert_contains $c "$R_OUT" 'folder./D/X=' 'add folder line instruction'
  assert_contains $c "$R_OUT" "$root/home/config.txt" 'config path'
  assert_contains $c "$R_OUT" 'work=업무, personal=개인' 'key list'
  assert_exit $c $R_CODE 0
}

T4_conflict() {
  c=T4_conflict; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" a.md '같은 제목' active P 2026-12-13T10:00 n1
  new_task "$board" a-LAPTOP.md '같은 제목' active P 2026-12-13T10:01 n2
  invoke_relay "$root" session-start "$(json sidc /q)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '⚠️' 'warning mark'
  assert_contains $c "$R_OUT" 'a.md' 'file 1'
  assert_contains $c "$R_OUT" 'a-LAPTOP.md' 'file 2'
}

T5_size() {
  c=T5_size; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  long=
  i=0; while [ $i -lt 200 ]; do long="${long}가"; i=$((i + 1)); done
  i=1
  while [ $i -le 30 ]; do
    n=$(printf '%02d' $i)
    new_task "$board" "t$n.md" "작업 $n" active P "2026-12-13T10:$n" "$long"
    i=$((i + 1))
  done
  invoke_relay "$root" session-start "$(json sidd /q)" 2026-12-13T15:00
  len=$(char_len "$R_OUT")
  [ "$len" -le 8000 ]; assert_true $c $? "len $len <= 8000"
  n=$(printf '%s\n' "$R_OUT" | grep -c '^[0-9][0-9]*\. ')
  [ "$n" -eq 10 ]; assert_true $c $? "10 items, got $n"
  assert_not_contains $c "$R_OUT" "$long" 'next truncated'
  # 60 characters + ellipsis, cut on a character boundary
  sixty=; i=0; while [ $i -lt 60 ]; do sixty="${sixty}가"; i=$((i + 1)); done
  assert_contains $c "$R_OUT" "다음: ${sixty}… (tasks/" 'cut at 60 characters'
}

# Same as T5 but with many long items so the 8,000-character cap itself is exercised.
T5b_cap() {
  c=T5b_cap; new_case $c; root=$CASE_ROOT
  board="$root/board"
  long=; i=0; while [ $i -lt 400 ]; do long="${long}나"; i=$((i + 1)); done
  write_file "$root/home/config.txt" "pc=$long${NL}default=work${NL}board.work=$board${NL}label.work=$long${NL}"
  i=1
  while [ $i -le 12 ]; do
    n=$(printf '%02d' $i)
    new_task "$board" "t$n.md" "작업 $n" active "$long$long" "2026-12-13T10:$n" x
    i=$((i + 1))
  done
  invoke_relay "$root" session-start "$(json sidd /q)" 2026-12-13T15:00
  len=$(char_len "$R_OUT")
  [ "$len" -eq 8000 ]; assert_true $c $? "capped to exactly 8000 chars, got $len"
  case $R_OUT in *"$NL") true ;; *) false ;; esac; assert_true $c $? 'ends with newline'
  if command -v iconv > /dev/null 2>&1; then
    printf '%s' "$R_OUT" | iconv -f UTF-8 -t UTF-8 > /dev/null 2>&1; assert_true $c $? 'still valid UTF-8 after cut'
  fi
  assert_exit $c $R_CODE 0
}

T14_korean_path() {
  c=T14_korean_path; new_case $c; root=$CASE_ROOT
  board="$root/원드라이브 문서/relay-board"
  write_file "$root/home/config.txt" "pc=집 노트북${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" 2026-12-13-한글.md '한글 제목 테스트' active '집 노트북' 2026-12-13T10:00 '다음 한글'
  invoke_relay "$root" session-start "$(json sid14 /q)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '한글 제목 테스트' 'korean title'
  assert_contains $c "$R_OUT" '2026-12-13-한글.md' 'korean filename'
  # LC_ALL=C: the match above is already byte-for-byte; check the raw UTF-8 bytes explicitly too
  assert_contains $c "$R_OUT" "$(printf '\355\225\234\352\270\200')" 'utf8 bytes match'
  assert_not_contains $c "$R_OUT" "$(printf '\357\277\275')" 'no replacement char'
}

T15_quoted() {
  c=T15_quoted; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" q.md '인용 테스트' active P 2026-12-13T10:00 '' '"견적: 3안 비교 \"최종\""'
  invoke_relay "$root" session-start "$(json sid15 /q)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '견적: 3안 비교 "최종"' 'quoted next'
}

T16_broken() {
  c=T16_broken; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "this line has no equals${NL}# comment${NL}${NL}pc=P${NL}default=work${NL}board.work=$board${NL}"
  write_file "$board/tasks/nofm.md" "그냥 본문만 있는 파일${NL}"
  write_file "$board/tasks/empty.md" ""
  new_task "$board" ok.md '정상 작업' active P 2026-12-13T10:00 '계속'
  invoke_relay "$root" session-start "$(json sid16 /q)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '정상 작업' 'good task still shown'
}

T_bind_line() {
  c=T_bind_line; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" mine.md '내 창의 작업' active P 2026-12-13T10:00 x
  write_file "$root/home/sessions/sidb.bind" "board=work${NL}task=tasks/mine.md${NL}"
  invoke_relay "$root" session-start "$(json sidb /q)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" '이 창의 작업: 내 창의 작업' 'bound task line'
}

T_noop_events() {
  c=T_noop_events; new_case $c; root=$CASE_ROOT
  for e in prompt stop; do
    invoke_relay "$root" $e "$(json sidn /q)" 2026-12-13T15:00
    assert_exit $c $R_CODE 0
    trimmed_empty "$R_OUT"; assert_true $c $? "$e prints nothing"
  done
}

# Windows holds a write lock on the file. POSIX has no mandatory locks: the closest equivalent is
# another process holding the file open for writing (still readable). An unreadable file (chmod 000)
# is checked as well when the file system honours it (not as root / not on DrvFs without metadata).
T_locked_file() {
  c=T_locked_file; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" locked.md '잠긴 작업' active P 2026-12-13T10:00 x
  exec 3>>"$board/tasks/locked.md"
  invoke_relay "$root" session-start "$(json sidl /q)" 2026-12-13T15:00
  exec 3>&-
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '잠긴 작업' 'task shown despite open write handle'
  new_task "$board" noread.md '못 읽는 작업' active P 2026-12-13T10:01 x
  chmod 000 "$board/tasks/noread.md" 2>/dev/null
  if [ -r "$board/tasks/noread.md" ]; then
    echo "NOTE [$c] chmod 000 not honoured here (root or DrvFs) - unreadable-file check skipped"
  else
    invoke_relay "$root" session-start "$(json sidl /q)" 2026-12-13T15:00
    assert_exit $c $R_CODE 0
    assert_contains $c "$R_OUT" '잠긴 작업' 'other task shown despite unreadable file'
    trimmed_empty "$R_ERR"; assert_true $c $? 'no stderr for unreadable file'
  fi
  chmod 644 "$board/tasks/noread.md" 2>/dev/null
}

T_illegal_chars() {
  c=T_illegal_chars; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" ok.md '정상 작업' active P 2026-12-13T10:00 x
  write_file "$root/home/sessions/sid.bind" "board=work${NL}task=tasks/a|b?.md${NL}"
  invoke_relay "$root" session-start "$(json 'bad|id' /q)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '[relay-board] PC: P' 'header printed'
  assert_contains $c "$R_OUT" '세션: unknown' 'invalid session id treated as unknown'
  assert_not_contains $c "$R_OUT" 'bad|id' 'invalid session id not echoed'
  assert_contains $c "$R_OUT" '정상 작업' 'task list printed'
  invoke_relay "$root" session-start "$(json sid /q)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '정상 작업' 'illegal bind task value does not kill summary'
}

# setup_bound <case> <seen|''> <by_session>   (seen '' = no .seen file)
setup_bound() {
  new_case "$1"
  board="$CASE_ROOT/board"
  write_file "$CASE_ROOT/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  long=; i=0; while [ $i -lt 100 ]; do long="${long}가"; i=$((i + 1)); done
  write_file "$board/tasks/x.md" "---${NL}title: \"공유 작업\"${NL}status: active${NL}pc: \"회사 노트북\"${NL}updated: 2026-12-12T18:05${NL}by_session: $3${NL}folder: \"C:\\fake\"${NL}progress: \"팀원별 초안 완료 $long\"${NL}next: \"대표님 피드백 반영 $long\"${NL}---${NL}"
  write_file "$CASE_ROOT/home/sessions/sidA-1111.bind" "board=work${NL}task=tasks/x.md${NL}"
  if [ -n "$2" ]; then write_file "$CASE_ROOT/home/sessions/sidA-1111.seen" "$2"; fi
}
T6_other_window() {
  c=T6_other_window; setup_bound $c 2026-12-12T10:00 ffff0000; root=$CASE_ROOT
  j='{"session_id":"sidA-1111","cwd":"C:\\q","prompt":"hi"}'
  invoke_relay "$root" prompt "$j" 2026-12-13T15:00
  echo "----- T6 sample output -----"; printf '%s' "$R_OUT"; echo "----------------------------"
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '다른 창에서 갱신' 'notice'
  assert_contains $c "$R_OUT" '회사 노트북' 'pc'
  assert_contains $c "$R_OUT" '12/12 18:05' 'updated'
  assert_contains $c "$R_OUT" '팀원별 초안 완료' 'progress'
  assert_contains $c "$R_OUT" '대표님 피드백 반영' 'next'
  len=$(char_len "$R_OUT")
  [ "$len" -le 600 ]; assert_true $c $? "len $len <= 600"
  invoke_relay "$root" prompt "$j" 2026-12-13T15:00
  trimmed_empty "$R_OUT"; assert_true $c $? 'second time silent'
}
T7_own_update() {
  c=T7_own_update; setup_bound $c 2026-12-12T10:00 sidA-111; root=$CASE_ROOT
  invoke_relay "$root" prompt '{"session_id":"sidA-1111","cwd":"C:\\q"}' 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  trimmed_empty "$R_OUT"; assert_true $c $? 'silent'
  seen=$(cat "$root/home/sessions/sidA-1111.seen")
  [ "$seen" = 2026-12-12T18:05 ]; assert_true $c $? "seen updated ($seen)"
}
T8_done_elsewhere() {
  c=T8_done_elsewhere; setup_bound $c 2026-12-12T10:00 ffff0000; root=$CASE_ROOT
  board="$root/board"
  mkdir -p "$board/done"
  mv "$board/tasks/x.md" "$board/done/x.md"
  invoke_relay "$root" prompt '{"session_id":"sidA-1111","cwd":"C:\\q"}' 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  assert_contains $c "$R_OUT" '다른 창에서 완료 처리됨' 'done notice'
  invoke_relay "$root" prompt '{"session_id":"sidA-1111","cwd":"C:\\q"}' 2026-12-13T15:00
  trimmed_empty "$R_OUT"; assert_true $c $? 'done notice only once'
}
T8b_unbound() {
  c=T8b_unbound; new_case $c; root=$CASE_ROOT
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$root/board${NL}"
  invoke_relay "$root" prompt '{"session_id":"sidZ","cwd":"C:\\q"}' 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  trimmed_empty "$R_OUT"; assert_true $c $? 'silent'
}
# no .seen yet: remember silently
T8c_first_prompt_silent() {
  c=T8c_first_prompt_silent; setup_bound $c '' ffff0000; root=$CASE_ROOT
  invoke_relay "$root" prompt '{"session_id":"sidA-1111","cwd":"C:\\q"}' 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  trimmed_empty "$R_OUT"; assert_true $c $? 'silent on first prompt'
  seen=$(cat "$root/home/sessions/sidA-1111.seen" 2>/dev/null)
  [ "$seen" = 2026-12-12T18:05 ]; assert_true $c $? "seen seeded ($seen)"
}

# ---------- stop hook ----------
stop_json() {
  printf '{"session_id":"%s","cwd":"C:\\\\q","transcript_path":"%s","stop_hook_active":%s}' "$1" "$(json_esc "$2")" "$3"
}
# setup_stop <case> <by_session> <withBind 1|0>
setup_stop() {
  new_case "$1"
  board="$CASE_ROOT/board"
  write_file "$CASE_ROOT/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  write_file "$board/tasks/s.md" "---${NL}title: \"저장 테스트\"${NL}status: active${NL}pc: \"P\"${NL}updated: 2026-12-13T10:00${NL}by_session: $2${NL}folder: \"C:\\fake\"${NL}progress: \"p\"${NL}next: \"n\"${NL}---${NL}"
  if [ "$3" = 1 ]; then write_file "$CASE_ROOT/home/sessions/sidS-1111.bind" "board=work${NL}task=tasks/s.md${NL}"; fi
}
# state_get <root> <key>
state_get() {
  f="$1/home/sessions/sidS-1111.state"
  [ -f "$f" ] || return 0
  awk -v k="$2" '{ i = index($0, "="); if (i > 1 && substr($0, 1, i - 1) == k) v = substr($0, i + 1) } END { printf "%s", v }' "$f"
}
T9_active_flag() {
  c=T9_active_flag; setup_stop $c ffff0000 0; root=$CASE_ROOT
  for n in 1 2 3; do
    invoke_relay "$root" stop "$(stop_json sidS-1111 "$root/none.jsonl" true)" 2026-12-13T15:00
    assert_exit $c $R_CODE 0
    trimmed_empty "$R_ERR"; assert_true $c $? 'no stderr'
  done
}
T10_unbound() {
  c=T10_unbound; setup_stop $c ffff0000 0; root=$CASE_ROOT
  j=$(stop_json sidS-1111 "$root/none.jsonl" false)
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 2
  assert_contains $c "$R_ERR" '연결되지 않았습니다' 'unbound msg'
  assert_contains $c "$R_ERR" '[relay-board]' 'prefix'
  assert_contains $c "$R_ERR" '세션: sidS-1111' 'session id in unbound msg'
  [ "$(state_get "$root" turns)" = 0 ]; assert_true $c $? 'turns reset'
  write_file "$root/home/sessions/sidS-1111.bind" "board=work${NL}task=none${NL}"
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
}
T11_edit_unsaved() {
  c=T11_edit_unsaved; setup_stop $c ffff0000 1; root=$CASE_ROOT
  write_file "$root/home/sessions/sidS-1111.state" "turns=0${NL}saved=2026-12-13T10:00${NL}"
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"type\":\"user\"}${NL}{\"type\":\"tool_use\",\"name\":\"Edit\",\"input\":{}}${NL}"
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$tp" false)" 2026-12-13T15:00
  assert_exit $c $R_CODE 2
  assert_contains $c "$R_ERR" '저장 필요' 'save msg'
  assert_contains $c "$R_ERR" 'tasks/s.md' 'task path'
  assert_contains $c "$R_ERR" '세션: sidS-1111' 'session id in save msg'
  [ "$(state_get "$root" turns)" = 0 ]; assert_true $c $? 'turns reset'
  size=$(wc -c < "$tp" | tr -d ' ')
  [ "$(state_get "$root" offset)" = "$size" ]; assert_true $c $? 'offset = size'
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$tp" false)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
}
T12_saved() {
  c=T12_saved; setup_stop $c sidS-111 1; root=$CASE_ROOT
  write_file "$root/home/sessions/sidS-1111.state" "turns=2${NL}saved=2026-12-12T09:00${NL}"
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"name\":\"Edit\"}${NL}"
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$tp" false)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  [ "$(state_get "$root" turns)" = 0 ]; assert_true $c $? 'turns=0'
  h=$(file_hash "$root/board/tasks/s.md")
  [ "$(state_get "$root" saved)" = "$h" ]; assert_true $c $? "saved = content hash ($(state_get "$root" saved))"
}
# relay.sh's content checksum: "crc-size" from cksum
file_hash() { cksum < "$1" | awk '{ printf "%s-%s", $1, $2 }'; }
# two saves within the same minute (same `updated`) are both recognised; an edit without a save is not
T21_same_minute_saves() {
  c=T21_same_minute_saves; setup_stop $c sidS-111 1; root=$CASE_ROOT
  task="$root/board/tasks/s.md"
  tp="$root/tr.jsonl"
  j=$(stop_json sidS-1111 "$tp" false)
  write_file "$tp" "{\"name\":\"Edit\"}${NL}"
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  write_file "$task" "---${NL}title: \"저장 테스트\"${NL}status: active${NL}pc: \"P\"${NL}updated: 2026-12-13T10:00${NL}by_session: sidS-111${NL}folder: \"C:/fake\"${NL}progress: \"두 번째 저장\"${NL}next: \"n\"${NL}---${NL}"
  printf '%s\n' '{"name":"Edit"}' >> "$tp"
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  [ "$(state_get "$root" saved)" = "$(file_hash "$task")" ]; assert_true $c $? 'second save recorded'
  printf '%s\n' '{"name":"Write"}' >> "$tp"
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 2
  assert_contains $c "$R_ERR" '저장 필요' 'edit without save still blocked'
}
T13_three_turns() {
  c=T13_no_edit_limit; setup_stop $c ffff0000 1; root=$CASE_ROOT
  write_file "$root/home/sessions/sidS-1111.state" "turns=0${NL}saved=2026-12-13T10:00${NL}"
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"type\":\"assistant\",\"text\":\"hello\"}${NL}"
  j=$(stop_json sidS-1111 "$tp" false)
  codes=
  for n in 1 2 3 4 5 6 7 8 9 10 11; do
    invoke_relay "$root" stop "$j" 2026-12-13T15:00
    codes="$codes${codes:+,}$R_CODE"
  done
  [ "$codes" = '0,0,0,0,0,0,0,0,0,2,0' ]; assert_true $c $? "codes $codes"
}
T18_bind_resets_counter() {
  c=T18_bind_resets_counter; setup_stop $c ffff0000 0; root=$CASE_ROOT
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"type\":\"assistant\",\"text\":\"hello\"}${NL}"
  j=$(stop_json sidS-1111 "$tp" false)
  invoke_relay "$root" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  [ "$(state_get "$root" turns)" = 1 ]; assert_true $c $? 'unbound turns=1'
  write_file "$root/home/sessions/sidS-1111.bind" "board=work${NL}task=tasks/s.md${NL}"
  codes=
  for n in 1 2 3 4 5 6 7 8 9; do
    invoke_relay "$root" stop "$j" 2026-12-13T15:00
    codes="$codes${codes:+,}$R_CODE"
  done
  [ "$codes" = '0,0,0,0,0,0,0,0,0' ]; assert_true $c $? "codes $codes"
}
T19_active_with_unsaved_edit() {
  c=T19_active_with_unsaved_edit; setup_stop $c ffff0000 1; root=$CASE_ROOT
  write_file "$root/home/sessions/sidS-1111.state" "turns=0${NL}saved=2026-12-13T10:00${NL}"
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"type\":\"tool_use\",\"name\":\"Edit\",\"input\":{}}${NL}"
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$tp" true)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  trimmed_empty "$R_ERR"; assert_true $c $? 'no stderr'
}
T17_missing_transcript() {
  c=T17_missing_transcript; setup_stop $c ffff0000 1; root=$CASE_ROOT
  write_file "$root/home/sessions/sidS-1111.state" "turns=0${NL}saved=2026-12-13T10:00${NL}"
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$root/nope/missing.jsonl" false)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  trimmed_empty "$R_ERR"; assert_true $c $? 'no error output'
  [ "$(state_get "$root" turns)" = 1 ]; assert_true $c $? 'turns counted'
}
# offset bookkeeping: only bytes after the stored offset are scanned; offset > size rescans from 0
T20_transcript_offset() {
  c=T20_transcript_offset; setup_stop $c ffff0000 1; root=$CASE_ROOT
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"type\":\"tool_use\",\"name\" : \"Write\"}${NL}"
  size=$(wc -c < "$tp" | tr -d ' ')
  write_file "$root/home/sessions/sidS-1111.state" "turns=0${NL}saved=2026-12-13T10:00${NL}offset=$size${NL}"
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$tp" false)" 2026-12-13T15:00
  assert_exit $c $R_CODE 0
  [ "$(state_get "$root" mode)" = bound ]; assert_true $c $? 'mode=bound'
  write_file "$root/home/sessions/sidS-1111.state" "turns=0${NL}saved=2026-12-13T10:00${NL}offset=999999${NL}"
  invoke_relay "$root" stop "$(stop_json sidS-1111 "$tp" false)" 2026-12-13T15:00
  assert_exit $c $R_CODE 2
  [ "$(state_get "$root" offset)" = "$size" ]; assert_true $c $? 'offset = size after rescan'
}

# session-start names the exact files: config, board folder (as written in config), this window's bind file
T22_paths_header() {
  c=T22_paths_header; new_case $c; root=$CASE_ROOT
  board="$root/원드라이브 문서/relay-board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" a.md '작업' active P 2026-12-13T10:00 x
  sid=sidP-1234
  invoke_relay "$root" session-start "$(json $sid /q)" 2026-12-13T15:00
  line="설정: $root/home/config.txt · 작업판 폴더: $board · 연결 파일: $root/home/sessions/$sid.bind"
  assert_contains $c "$R_OUT" "$line" 'paths line'
  [ "$(printf '%s\n' "$R_OUT" | sed -n 2p)" = "$line" ]; assert_true $c $? 'paths line right after the header'
  assert_exit $c $R_CODE 0
}

# invalid session ids become "unknown"; bind task= values that leave the board count as none
T23_sanitize() {
  c=T23_sanitize; new_case $c; root=$CASE_ROOT
  board="$root/board"
  write_file "$root/home/config.txt" "pc=P${NL}default=work${NL}board.work=$board${NL}"
  new_task "$board" in.md '안쪽 작업' active P 2026-12-13T10:00 x
  write_file "$root/outside.md" "---${NL}title: \"바깥 작업\"${NL}status: active${NL}pc: \"Q\"${NL}updated: 2026-12-13T11:00${NL}by_session: ffff0000${NL}progress: \"p\"${NL}next: \"n\"${NL}---${NL}"
  x101=; i=0; while [ $i -lt 101 ]; do x101="${x101}x"; i=$((i + 1)); done
  for bad in '../../evil' 'a b' "$x101"; do
    invoke_relay "$root" session-start "$(json "$bad" /q)" 2026-12-13T15:00
    assert_contains $c "$R_OUT" '세션: unknown' "bad id -> unknown (${#bad})"
  done
  ok="Ab_9-${x101#xxxxxx}"
  invoke_relay "$root" session-start "$(json "$ok" /q)" 2026-12-13T15:00
  assert_contains $c "$R_OUT" "세션: $ok" '100-char id kept'
  tp="$root/tr.jsonl"
  write_file "$tp" "{\"name\":\"Edit\"}${NL}"
  for rel in '../outside.md' 'tasks/../../outside.md' "$root/outside.md" 'C:/outside.md' '\outside.md'; do
    write_file "$root/home/sessions/sidT.bind" "board=work${NL}task=$rel${NL}"
    write_file "$root/home/sessions/sidT.seen" 2026-12-01T00:00
    invoke_relay "$root" session-start "$(json sidT /q)" 2026-12-13T15:00
    assert_not_contains $c "$R_OUT" '바깥 작업' "session-start ignores $rel"
    invoke_relay "$root" prompt "$(json sidT /q)" 2026-12-13T15:00
    trimmed_empty "$R_OUT"; assert_true $c $? "prompt silent for $rel"
    for n in 1 2; do
      invoke_relay "$root" stop "$(stop_json sidT "$tp" false)" 2026-12-13T15:00
      assert_exit $c $R_CODE 0
    done
  done
}

# output is UTF-8 without BOM; Korean in the hook input (cwd, also \u escapes) comes back intact
first3() { head -c 3 "$1" | od -An -tx1 | tr -d ' \n'; }
T24_encoding() {
  c=T24_encoding; new_case $c; root=$CASE_ROOT
  write_file "$root/home/config.txt" "pc=집 노트북${NL}default=ask${NL}board.work=$root/bw${NL}board.personal=$root/bp${NL}label.work=업무${NL}label.personal=개인${NL}"
  invoke_relay "$root" session-start "$(json sidE '/한글 폴더/하위')" 2026-12-13T15:00
  [ -s "$root/.out" ]; assert_true $c $? 'has output'
  [ "$(first3 "$root/.out")" != efbbbf ]; assert_true $c $? 'stdout has no BOM'
  [ "$(head -c 1 "$root/.out")" = '[' ]; assert_true $c $? 'stdout starts with ['
  assert_contains $c "$R_OUT" 'folder./한글 폴더/하위=' 'korean cwd round-trips'
  assert_contains $c "$R_OUT" 'PC: 집 노트북' 'korean config value'
  assert_not_contains $c "$R_OUT" "$(printf '\357\277\275')" 'no replacement char'
  [ "$(printf '%s\n' "$R_OUT" | sed -n 1p)" = '[relay-board] PC: 집 노트북 · 세션: sidE' ]; assert_true $c $? 'ask: line 1'
  case $(printf '%s\n' "$R_OUT" | sed -n 2p) in '이 폴더(/한글 폴더/하위)는'*) true ;; *) false ;; esac; assert_true $c $? 'ask: line 2'
  case $(printf '%s\n' "$R_OUT" | sed -n 3p) in '답을 받으면 '*) true ;; *) false ;; esac; assert_true $c $? 'ask: line 3'
  invoke_relay "$root" session-start '{"session_id":"sidE","cwd":"/\ud55c\uae00"}' 2026-12-13T15:00
  assert_contains $c "$R_OUT" 'folder./한글=' 'json \u escapes decoded'
  # stderr (Stop block message) too
  setup_stop T24_encoding_stop ffff0000 0; root2=$CASE_ROOT
  j=$(stop_json sidS-1111 "$root2/none.jsonl" false)
  invoke_relay "$root2" stop "$j" 2026-12-13T15:00
  invoke_relay "$root2" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 2
  [ "$(first3 "$root2/.err")" != efbbbf ]; assert_true $c $? 'stderr has no BOM'
  [ "$(head -c 1 "$root2/.err")" = '[' ]; assert_true $c $? 'stderr starts with ['
  assert_contains $c "$R_ERR" '연결되지 않았습니다' 'korean stderr'
}

# T25: scheduled/print-mode runs (entrypoint sdk-cli) and RELAY_BOARD_OFF=1 -> hooks stay silent, never block
T25_off_switch() {
  c=T25_off_switch
  for ex in RELAY_BOARD_OFF=1 CLAUDE_CODE_ENTRYPOINT=sdk-cli; do
    tag=${ex%%=*}
    export "$ex"
    new_case "${c}_$tag"; root=$CASE_ROOT
    invoke_relay "$root" session-start "$(json sidO /x)" 2026-12-13T15:00
    [ -z "$R_OUT" ]; assert_true $c $? "$tag : session-start silent"
    setup_stop "${c}_stop_$tag" ffff0000 0; root2=$CASE_ROOT
    j=$(stop_json sidO-1111 "$root2/none.jsonl" false)
    invoke_relay "$root2" stop "$j" 2026-12-13T15:00
    invoke_relay "$root2" stop "$j" 2026-12-13T15:00
    assert_exit $c $R_CODE 0
    [ -z "$R_ERR" ]; assert_true $c $? "$tag : stop silent"
    unset "$tag"
  done
  # control: without the switch the same unbound window is blocked
  setup_stop "${c}_control" ffff0000 0; root3=$CASE_ROOT
  j=$(stop_json sidO-2222 "$root3/none.jsonl" false)
  invoke_relay "$root3" stop "$j" 2026-12-13T15:00
  invoke_relay "$root3" stop "$j" 2026-12-13T15:00
  assert_exit $c $R_CODE 2
}

# ---------- run ----------
mkdir -p "$TMP_ROOT"
for t in T1_no_config T2_summary T3_board_resolve T4_conflict T5_size T5b_cap T14_korean_path T15_quoted T16_broken \
  T_bind_line T_noop_events T_locked_file T_illegal_chars T6_other_window T7_own_update T8_done_elsewhere \
  T8b_unbound T8c_first_prompt_silent T9_active_flag T10_unbound T11_edit_unsaved T12_saved T21_same_minute_saves T13_three_turns \
  T18_bind_resets_counter T19_active_with_unsaved_edit T17_missing_transcript T20_transcript_offset \
  T22_paths_header T23_sanitize T24_encoding T25_off_switch; do
  $t
done
echo "PASS $PASS / FAIL $FAIL"
if [ "$FAIL" -gt 0 ]; then echo "Failed cases:$FAILED"; exit 1; fi
exit 0
