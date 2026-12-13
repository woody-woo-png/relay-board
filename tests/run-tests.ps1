$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$utf8 = New-Object Text.UTF8Encoding $false
$repo = Split-Path -Parent $PSScriptRoot
$script:relay = Join-Path $repo 'scripts\relay.ps1'
$tmpRoot = Join-Path $PSScriptRoot 'tmp'
$script:pass = 0
$script:fail = 0
$script:failedCases = @()

# ---------- assertion helpers ----------
function Fail-Case($case, $msg) {
  $script:fail++
  $script:failedCases += $case
  Write-Host ("FAIL [{0}] {1}" -f $case, $msg)
}
function Pass-Case($case, $msg) { $script:pass++ }
function Assert-Contains($case, $text, $needle, $label) {
  if ($text.Contains($needle)) { Pass-Case $case $label } else { Fail-Case $case ("missing '{0}' ({1})" -f $needle, $label) }
}
function Assert-NotContains($case, $text, $needle, $label) {
  if (-not $text.Contains($needle)) { Pass-Case $case $label } else { Fail-Case $case ("unexpected '{0}' ({1})" -f $needle, $label) }
}
function Assert-Exit($case, $actual, $expected) {
  if ($actual -eq $expected) { Pass-Case $case 'exit' } else { Fail-Case $case ("exit {0} != {1}" -f $actual, $expected) }
}
function Assert-True($case, $cond, $label) {
  if ($cond) { Pass-Case $case $label } else { Fail-Case $case $label }
}

# ---------- fixture helpers ----------
function New-Case($case) {
  $root = Join-Path $tmpRoot $case
  if (Test-Path $root) { Remove-Item -Recurse -Force $root }
  New-Item -ItemType Directory -Force (Join-Path $root 'home') | Out-Null
  return $root
}
function Write-File($path, $text) {
  $dir = Split-Path -Parent $path
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
  [IO.File]::WriteAllText($path, $text, $utf8)
}
function New-Task($board, $file, $title, $status, $pc, $updated, $next, $rawNext) {
  $nx = if ($rawNext) { $rawNext } else { '"' + $next + '"' }
  $t = "---`ntitle: `"$title`"`nstatus: $status`npc: `"$pc`"`nupdated: $updated`nby_session: 1a2b3c4d`nfolder: `"C:\fake\dir`"`nprogress: `"p`"`nnext: $nx`n---`n## 상세`n"
  Write-File (Join-Path $board "tasks\$file") $t
}
function Invoke-Relay($root, $event, $json, $now, $envx) {
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  # same flags as hooks/run-hook.cmd
  $psi.Arguments = '-NoLogo -NonInteractive -NoProfile -ExecutionPolicy RemoteSigned -File "' + $script:relay + '" ' + $event
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.EnvironmentVariables['RELAY_HOME'] = (Join-Path $root 'home')
  if ($now) { $psi.EnvironmentVariables['RELAY_NOW'] = $now }
  # tests may run inside a Claude session: pin an interactive entrypoint, then apply overrides
  $psi.EnvironmentVariables['CLAUDE_CODE_ENTRYPOINT'] = 'cli'
  $psi.EnvironmentVariables.Remove('RELAY_BOARD_OFF')
  if ($envx) { foreach ($k in $envx.Keys) { $psi.EnvironmentVariables[$k] = $envx[$k] } }
  $p = [Diagnostics.Process]::Start($psi)
  $bytes = $utf8.GetBytes($json)
  $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
  $p.StandardInput.Close()
  # raw bytes (no BOM detection/stripping), decoded as UTF-8 afterwards
  $errTask = $p.StandardError.BaseStream.CopyToAsync(($errMs = New-Object IO.MemoryStream))
  $outMs = New-Object IO.MemoryStream
  $p.StandardOutput.BaseStream.CopyTo($outMs)
  $errTask.Wait()
  $p.WaitForExit()
  $ob = $outMs.ToArray(); $eb = $errMs.ToArray()
  return @{ out = $utf8.GetString($ob); err = $utf8.GetString($eb); outBytes = $ob; errBytes = $eb; code = $p.ExitCode }
}
function Test-NoBom($b) { return -not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) }
function Json($sid, $cwd) {
  return ('{{"session_id":"{0}","cwd":"{1}","source":"startup"}}' -f $sid, ($cwd -replace '\\', '\\'))
}

# ---------- cases ----------
function T1_no_config {
  $c = 'T1_no_config'; $root = New-Case $c
  $r = Invoke-Relay $root 'session-start' (Json 'sid1' 'C:\a') '2026-12-13T15:00'
  Assert-Contains $c $r.out '/relay-board:setup' 'setup hint'
  Assert-Contains $c $r.out '세션: sid1' 'session id in no-config message'
  Assert-Exit $c $r.code 0
}

function T2_summary {
  $c = 'T2_summary'; $root = New-Case $c
  $board = Join-Path $root 'board\relay-board'
  Write-File (Join-Path $root 'home\config.txt') "pc=집 노트북`nlang=ko`ndefault=work`nboard.work=$board`nlabel.work=업무`n"
  New-Task $board '2026-12-13-b.md' '둘째 작업' 'active' '회사 노트북' '2026-12-12T18:05' '대표님 피드백 반영'
  New-Task $board '2026-12-13-a.md' '첫째 작업' 'active' '집 노트북' '2026-12-13T10:00' '초안 검토'
  New-Task $board '2026-12-10-c.md' '셋째 작업' 'active' '집 노트북' '2026-12-10T09:00' '자료 정리'
  New-Task $board '2026-12-04-old.md' '오래된 작업' 'active' '집 노트북' '2026-12-04T09:00' '예전 일'
  New-Task $board '2026-12-01-w.md' '대기 작업' 'waiting' '집 노트북' '2026-12-11T09:00' '답변 기다림'
  $sid = '1a2b3c4d-1111-2222-3333-444455556666'
  $r = Invoke-Relay $root 'session-start' (Json $sid 'C:\x') '2026-12-13T15:00'
  Write-Host "----- T2 sample output -----"; Write-Host $r.out; Write-Host "----------------------------"
  Assert-Exit $c $r.code 0
  Assert-Contains $c $r.out '진행 중' 'header'
  $i1 = $r.out.IndexOf('첫째 작업'); $i2 = $r.out.IndexOf('둘째 작업'); $i3 = $r.out.IndexOf('셋째 작업')
  Assert-True $c ($i1 -ge 0 -and $i1 -lt $i2 -and $i2 -lt $i3) 'order 12/13 -> 12/12 -> 12/10'
  Assert-Contains $c $r.out '대기 2건' 'waiting count'
  Assert-NotContains $c $r.out '오래된 작업' 'stale active not in progress list'
  Assert-Contains $c $r.out '회사 노트북' 'pc'
  Assert-Contains $c $r.out '대표님 피드백 반영' 'next'
  Assert-Contains $c $r.out $sid 'full session id'
  Assert-Contains $c $r.out '12/12 18:05' 'date format'
  Assert-Contains $c $r.out '작업판: 업무' 'board label'
  Assert-Contains $c $r.out '(bind: board=work)' 'board key shown for the bind line'
  Assert-Contains $c $r.out 'PC: 집 노트북' 'pc name'
  Assert-Contains $c $r.out 'relay-board 스킬을 따르세요' 'rules line'
}

function T3_board_resolve {
  $c = 'T3_board_resolve'; $root = New-Case $c
  $bw = Join-Path $root 'bw'; $bp = Join-Path $root 'bp'
  New-Item -ItemType Directory -Force $bw, $bp | Out-Null
  Write-File (Join-Path $root 'home\config.txt') "pc=집 노트북`ndefault=ask`nboard.work=$bw`nboard.personal=$bp`nlabel.work=업무`nlabel.personal=개인`nfolder.C:\A=personal`nfolder.C:\A\B=work`n"
  $r = Invoke-Relay $root 'session-start' (Json 'sidx' 'c:/a/b/c') '2026-12-13T15:00'
  Assert-Contains $c $r.out '작업판: 업무' 'longest prefix, case-insens, slash'
  $r2 = Invoke-Relay $root 'session-start' (Json 'sidy' 'D:\X') '2026-12-13T15:00'
  Assert-Contains $c $r2.out '업무인가요, 개인인가요' 'ask question'
  Assert-Contains $c $r2.out 'folder.D:\X=' 'add folder line instruction'
  Assert-Exit $c $r2.code 0
}

function T4_conflict {
  $c = 'T4_conflict'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'a.md' '같은 제목' 'active' 'P' '2026-12-13T10:00' 'n1'
  New-Task $board 'a-LAPTOP.md' '같은 제목' 'active' 'P' '2026-12-13T10:01' 'n2'
  $r = Invoke-Relay $root 'session-start' (Json 'sidc' 'C:\q') '2026-12-13T15:00'
  Assert-Contains $c $r.out '⚠️' 'warning mark'
  Assert-Contains $c $r.out 'a.md' 'file 1'
  Assert-Contains $c $r.out 'a-LAPTOP.md' 'file 2'
}

function T5_size {
  $c = 'T5_size'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  $long = ('가' * 200)
  1..30 | ForEach-Object {
    New-Task $board ("t{0:00}.md" -f $_) ("작업 {0:00}" -f $_) 'active' 'P' ("2026-12-13T10:{0:00}" -f $_) $long
  }
  $r = Invoke-Relay $root 'session-start' (Json 'sidd' 'C:\q') '2026-12-13T15:00'
  Assert-True $c ($r.out.Length -le 8000) ("len {0} <= 8000" -f $r.out.Length)
  $n = ([regex]::Matches($r.out, '(?m)^\d+\. ')).Count
  Assert-True $c ($n -eq 10) ("10 items, got $n")
  Assert-NotContains $c $r.out $long 'next truncated'
}

function T14_korean_path {
  $c = 'T14_korean_path'; $root = New-Case $c
  $board = Join-Path $root '원드라이브 문서\relay-board'
  Write-File (Join-Path $root 'home\config.txt') "pc=집 노트북`ndefault=work`nboard.work=$board`n"
  New-Task $board '2026-12-13-한글.md' '한글 제목 테스트' 'active' '집 노트북' '2026-12-13T10:00' '다음 한글'
  $r = Invoke-Relay $root 'session-start' (Json 'sid14' 'C:\q') '2026-12-13T15:00'
  Assert-Contains $c $r.out '한글 제목 테스트' 'korean title'
  Assert-Contains $c $r.out '2026-12-13-한글.md' 'korean filename'
  $bytes = $utf8.GetBytes('한글 제목 테스트')
  $outBytes = $utf8.GetBytes($r.out)
  $hex = ($bytes | % { $_.ToString('x2') }) -join ''
  $outHex = ($outBytes | % { $_.ToString('x2') }) -join ''
  Assert-True $c ($outHex.Contains($hex)) 'utf8 bytes match'
  Assert-NotContains $c $r.out ([string][char]0xFFFD) 'no replacement char'
}

function T15_quoted {
  $c = 'T15_quoted'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'q.md' '인용 테스트' 'active' 'P' '2026-12-13T10:00' $null '"견적: 3안 비교 \"최종\""'
  $r = Invoke-Relay $root 'session-start' (Json 'sid15' 'C:\q') '2026-12-13T15:00'
  Assert-Contains $c $r.out '견적: 3안 비교 "최종"' 'quoted next'
}

function T16_broken {
  $c = 'T16_broken'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "this line has no equals`n# comment`n`npc=P`ndefault=work`nboard.work=$board`n"
  Write-File (Join-Path $board 'tasks\nofm.md') "그냥 본문만 있는 파일`n"
  Write-File (Join-Path $board 'tasks\empty.md') ""
  New-Task $board 'ok.md' '정상 작업' 'active' 'P' '2026-12-13T10:00' '계속'
  $r = Invoke-Relay $root 'session-start' (Json 'sid16' 'C:\q') '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-Contains $c $r.out '정상 작업' 'good task still shown'
}

function T_bind_line {
  $c = 'T_bind_line'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'mine.md' '내 창의 작업' 'active' 'P' '2026-12-13T10:00' 'x'
  Write-File (Join-Path $root 'home\sessions\sidb.bind') "board=work`ntask=tasks/mine.md`n"
  $r = Invoke-Relay $root 'session-start' (Json 'sidb' 'C:\q') '2026-12-13T15:00'
  Assert-Contains $c $r.out '이 창의 작업: 내 창의 작업' 'bound task line'
}

function T_noop_events {
  $c = 'T_noop_events'; $root = New-Case $c
  foreach ($e in 'prompt', 'stop') {
    $r = Invoke-Relay $root $e (Json 'sidn' 'C:\q') '2026-12-13T15:00'
    Assert-Exit $c $r.code 0
    Assert-True $c ($r.out.Trim() -eq '') "$e prints nothing"
  }
}

function T_locked_file {
  $c = 'T_locked_file'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'locked.md' '잠긴 작업' 'active' 'P' '2026-12-13T10:00' 'x'
  $fs = New-Object IO.FileStream((Join-Path $board 'tasks\locked.md'), [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite)
  try {
    $r = Invoke-Relay $root 'session-start' (Json 'sidl' 'C:\q') '2026-12-13T15:00'
  } finally { $fs.Dispose() }
  Assert-Exit $c $r.code 0
  Assert-Contains $c $r.out '잠긴 작업' 'task shown despite write lock'
}

function T_illegal_chars {
  $c = 'T_illegal_chars'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'ok.md' '정상 작업' 'active' 'P' '2026-12-13T10:00' 'x'
  Write-File (Join-Path $root 'home\sessions\sid.bind') "board=work`ntask=tasks/a|b?.md`n"
  $r = Invoke-Relay $root 'session-start' (Json 'bad|id' 'C:\q') '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-Contains $c $r.out '[relay-board] PC: P' 'header printed'
  Assert-Contains $c $r.out '세션: unknown' 'invalid session id treated as unknown'
  Assert-NotContains $c $r.out 'bad|id' 'invalid session id not echoed'
  Assert-Contains $c $r.out '정상 작업' 'task list printed'
  $r2 = Invoke-Relay $root 'session-start' (Json 'sid' 'C:\q') '2026-12-13T15:00'
  Assert-Exit $c $r2.code 0
  Assert-Contains $c $r2.out '정상 작업' 'illegal bind task value does not kill summary'
}

function Setup-Bound($c, $sid8, $seen, $byLine) {
  $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  $long = '가' * 100
  $t = "---`ntitle: `"공유 작업`"`nstatus: active`npc: `"회사 노트북`"`nupdated: 2026-12-12T18:05`nby_session: $byLine`nfolder: `"C:\fake`"`nprogress: `"팀원별 초안 완료 $long`"`nnext: `"대표님 피드백 반영 $long`"`n---`n"
  Write-File (Join-Path $board 'tasks\x.md') $t
  Write-File (Join-Path $root 'home\sessions\sidA-1111.bind') "board=work`ntask=tasks/x.md`n"
  if ($null -ne $seen) { Write-File (Join-Path $root 'home\sessions\sidA-1111.seen') $seen }
  return $root
}
function T6_other_window {
  $c = 'T6_other_window'; $root = Setup-Bound $c 'x' '2026-12-12T10:00' 'ffff0000'
  $j = '{"session_id":"sidA-1111","cwd":"C:\\q","prompt":"hi"}'
  $r = Invoke-Relay $root 'prompt' $j '2026-12-13T15:00'
  Write-Host "----- T6 sample output -----"; Write-Host $r.out; Write-Host "----------------------------"
  Assert-Exit $c $r.code 0
  Assert-Contains $c $r.out '다른 창에서 갱신' 'notice'
  Assert-Contains $c $r.out '회사 노트북' 'pc'
  Assert-Contains $c $r.out '12/12 18:05' 'updated'
  Assert-Contains $c $r.out '팀원별 초안 완료' 'progress'
  Assert-Contains $c $r.out '대표님 피드백 반영' 'next'
  Assert-True $c ($r.out.Length -le 600) ("len {0} <= 600" -f $r.out.Length)
  $r2 = Invoke-Relay $root 'prompt' $j '2026-12-13T15:00'
  Assert-True $c ($r2.out.Trim() -eq '') 'second time silent'
}
function T7_own_update {
  $c = 'T7_own_update'; $root = Setup-Bound $c 'x' '2026-12-12T10:00' 'sidA-111'
  $r = Invoke-Relay $root 'prompt' '{"session_id":"sidA-1111","cwd":"C:\\q"}' '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-True $c ($r.out.Trim() -eq '') 'silent'
  $seen = [IO.File]::ReadAllText((Join-Path $root 'home\sessions\sidA-1111.seen')).Trim()
  Assert-True $c ($seen -eq '2026-12-12T18:05') "seen updated ($seen)"
}
function T8_done_elsewhere {
  $c = 'T8_done_elsewhere'; $root = Setup-Bound $c 'x' '2026-12-12T10:00' 'ffff0000'
  $board = Join-Path $root 'board'
  New-Item -ItemType Directory -Force (Join-Path $board 'done') | Out-Null
  Move-Item (Join-Path $board 'tasks\x.md') (Join-Path $board 'done\x.md')
  $r = Invoke-Relay $root 'prompt' '{"session_id":"sidA-1111","cwd":"C:\\q"}' '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-Contains $c $r.out '다른 창에서 완료 처리됨' 'done notice'
}
function T8b_unbound {
  $c = 'T8b_unbound'; $root = New-Case $c
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$(Join-Path $root 'board')`n"
  $r = Invoke-Relay $root 'prompt' '{"session_id":"sidZ","cwd":"C:\\q"}' '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-True $c ($r.out.Trim() -eq '') 'silent'
}

# ---------- stop hook ----------
function StopJson($sid, $tp, $active) {
  $a = if ($active) { 'true' } else { 'false' }
  return ('{{"session_id":"{0}","cwd":"C:\\q","transcript_path":"{1}","stop_hook_active":{2}}}' -f $sid, ($tp -replace '\\', '\\'), $a)
}
function Setup-Stop($c, $byLine, $withBind) {
  $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  $t = "---`ntitle: `"저장 테스트`"`nstatus: active`npc: `"P`"`nupdated: 2026-12-13T10:00`nby_session: $byLine`nfolder: `"C:\fake`"`nprogress: `"p`"`nnext: `"n`"`n---`n"
  Write-File (Join-Path $board 'tasks\s.md') $t
  if ($withBind) { Write-File (Join-Path $root 'home\sessions\sidS-1111.bind') "board=work`ntask=tasks/s.md`n" }
  return $root
}
function Read-State($root) {
  $h = @{}
  $f = Join-Path $root 'home\sessions\sidS-1111.state'
  if (Test-Path $f) { foreach ($l in [IO.File]::ReadAllText($f) -split "`r?`n") { $i = $l.IndexOf('='); if ($i -gt 0) { $h[$l.Substring(0, $i)] = $l.Substring($i + 1) } } }
  return $h
}
function T9_active_flag {
  $c = 'T9_active_flag'; $root = Setup-Stop $c 'ffff0000' $false
  foreach ($n in 1..3) {
    $r = Invoke-Relay $root 'stop' (StopJson 'sidS-1111' (Join-Path $root 'none.jsonl') $true) '2026-12-13T15:00'
    Assert-Exit $c $r.code 0
    Assert-True $c ($r.err.Trim() -eq '') 'no stderr'
  }
}
function T10_unbound {
  $c = 'T10_unbound'; $root = Setup-Stop $c 'ffff0000' $false
  $j = StopJson 'sidS-1111' (Join-Path $root 'none.jsonl') $false
  $r1 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r1.code 0
  $r2 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r2.code 2
  Assert-Contains $c $r2.err '연결되지 않았습니다' 'unbound msg'
  Assert-Contains $c $r2.err '[relay-board]' 'prefix'
  Assert-Contains $c $r2.err '세션: sidS-1111' 'session id in unbound msg'
  Assert-True $c ((Read-State $root)['turns'] -eq '0') 'turns reset'
  Write-File (Join-Path $root 'home\sessions\sidS-1111.bind') "board=work`ntask=none`n"
  $r3 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r3.code 0
  $r4 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r4.code 0
}
function T11_edit_unsaved {
  $c = 'T11_edit_unsaved'; $root = Setup-Stop $c 'ffff0000' $true
  Write-File (Join-Path $root 'home\sessions\sidS-1111.state') "turns=0`nsaved=2026-12-13T10:00`n"
  $tp = Join-Path $root 'tr.jsonl'
  Write-File $tp ('{"type":"user"}' + "`n" + '{"type":"tool_use","name":"Edit","input":{}}' + "`n")
  $r = Invoke-Relay $root 'stop' (StopJson 'sidS-1111' $tp $false) '2026-12-13T15:00'
  Assert-Exit $c $r.code 2
  Assert-Contains $c $r.err '저장 필요' 'save msg'
  Assert-Contains $c $r.err 'tasks\s.md' 'task path'
  Assert-Contains $c $r.err '세션: sidS-1111' 'session id in save msg'
  $st = Read-State $root
  Assert-True $c ($st['turns'] -eq '0') 'turns reset'
  Assert-True $c ([int64]$st['offset'] -eq (Get-Item $tp).Length) 'offset = size'
  $r2 = Invoke-Relay $root 'stop' (StopJson 'sidS-1111' $tp $false) '2026-12-13T15:00'
  Assert-Exit $c $r2.code 0
}
function T12_saved {
  $c = 'T12_saved'; $root = Setup-Stop $c 'sidS-111' $true
  Write-File (Join-Path $root 'home\sessions\sidS-1111.state') "turns=2`nsaved=2026-12-12T09:00`n"
  $tp = Join-Path $root 'tr.jsonl'
  Write-File $tp ('{"name":"Edit"}' + "`n")
  $r = Invoke-Relay $root 'stop' (StopJson 'sidS-1111' $tp $false) '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  $st = Read-State $root
  Assert-True $c ($st['turns'] -eq '0') 'turns=0'
  $h = Get-Stamp (Join-Path $root 'board\tasks\s.md')
  Assert-True $c ($st['saved'] -eq $h) "saved = write time + size ($($st['saved']))"
}
# relay.ps1's save stamp: "<LastWriteTimeUtc ticks>-<length>"
function Get-Stamp($path) { $fi = Get-Item -LiteralPath $path; return ('{0}-{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length) }
# two saves within the same minute (same `updated`) are both recognised; an edit without a save is not
function T21_same_minute_saves {
  $c = 'T21_same_minute_saves'; $root = Setup-Stop $c 'sidS-111' $true
  $task = Join-Path $root 'board\tasks\s.md'
  $tp = Join-Path $root 'tr.jsonl'
  $j = StopJson 'sidS-1111' $tp $false
  Write-File $tp ('{"name":"Edit"}' + "`n")
  $r1 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r1.code 0
  $first = (Get-Item -LiteralPath $task).LastWriteTimeUtc
  # second save: same `updated`, same size (only "p" -> "q"), write time 1 ms later
  $t2 = "---`ntitle: `"저장 테스트`"`nstatus: active`npc: `"P`"`nupdated: 2026-12-13T10:00`nby_session: sidS-111`nfolder: `"C:\fake`"`nprogress: `"q`"`nnext: `"n`"`n---`n"
  Write-File $task $t2
  (Get-Item -LiteralPath $task).LastWriteTimeUtc = $first.AddMilliseconds(1)
  [IO.File]::AppendAllText($tp, '{"name":"Edit"}' + "`n", $utf8)
  $r2 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r2.code 0
  Assert-True $c ((Read-State $root)['saved'] -eq (Get-Stamp $task)) 'second save recorded'
  [IO.File]::AppendAllText($tp, '{"name":"Write"}' + "`n", $utf8)
  $r3 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r3.code 2
  Assert-Contains $c $r3.err '저장 필요' 'edit without save still blocked'
}
function T13_three_turns {
  $c = 'T13_no_edit_limit'; $root = Setup-Stop $c 'ffff0000' $true
  Write-File (Join-Path $root 'home\sessions\sidS-1111.state') "turns=0`nsaved=2026-12-13T10:00`n"
  $tp = Join-Path $root 'tr.jsonl'
  Write-File $tp ('{"type":"assistant","text":"hello"}' + "`n")
  $j = StopJson 'sidS-1111' $tp $false
  $codes = @()
  foreach ($n in 1..11) { $codes += (Invoke-Relay $root 'stop' $j '2026-12-13T15:00').code }
  Assert-True $c (($codes -join ',') -eq '0,0,0,0,0,0,0,0,0,2,0') ("codes " + ($codes -join ','))
}
function T18_bind_resets_counter {
  $c = 'T18_bind_resets_counter'; $root = Setup-Stop $c 'ffff0000' $false
  $tp = Join-Path $root 'tr.jsonl'
  Write-File $tp ('{"type":"assistant","text":"hello"}' + "`n")
  $j = StopJson 'sidS-1111' $tp $false
  $r0 = Invoke-Relay $root 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r0.code 0
  Assert-True $c ((Read-State $root)['turns'] -eq '1') 'unbound turns=1'
  Write-File (Join-Path $root 'home\sessions\sidS-1111.bind') "board=work`ntask=tasks/s.md`n"
  $codes = @()
  foreach ($n in 1..9) { $codes += (Invoke-Relay $root 'stop' $j '2026-12-13T15:00').code }
  Assert-True $c (($codes -join ',') -eq '0,0,0,0,0,0,0,0,0') ("codes " + ($codes -join ','))
}
function T19_active_with_unsaved_edit {
  $c = 'T19_active_with_unsaved_edit'; $root = Setup-Stop $c 'ffff0000' $true
  Write-File (Join-Path $root 'home\sessions\sidS-1111.state') "turns=0`nsaved=2026-12-13T10:00`n"
  $tp = Join-Path $root 'tr.jsonl'
  Write-File $tp ('{"type":"tool_use","name":"Edit","input":{}}' + "`n")
  $r = Invoke-Relay $root 'stop' (StopJson 'sidS-1111' $tp $true) '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-True $c ($r.err.Trim() -eq '') 'no stderr'
}function T17_missing_transcript {
  $c = 'T17_missing_transcript'; $root = Setup-Stop $c 'ffff0000' $true
  Write-File (Join-Path $root 'home\sessions\sidS-1111.state') "turns=0`nsaved=2026-12-13T10:00`n"
  $r = Invoke-Relay $root 'stop' (StopJson 'sidS-1111' (Join-Path $root 'nope\missing.jsonl') $false) '2026-12-13T15:00'
  Assert-Exit $c $r.code 0
  Assert-True $c ($r.err.Trim() -eq '') 'no error output'
  Assert-True $c ((Read-State $root)['turns'] -eq '1') 'turns counted'
}

# session-start names the exact files: config, board folder (as written in config), this window's bind file
function T22_paths_header {
  $c = 'T22_paths_header'; $root = New-Case $c
  $board = Join-Path $root '원드라이브 문서\relay-board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'a.md' '작업' 'active' 'P' '2026-12-13T10:00' 'x'
  $sid = 'sidP-1234'
  $r = Invoke-Relay $root 'session-start' (Json $sid 'C:\q') '2026-12-13T15:00'
  $home2 = Join-Path $root 'home'
  $line = '설정: {0}\config.txt · 작업판 폴더: {1} · 연결 파일: {0}\sessions\{2}.bind' -f $home2, $board, $sid
  Assert-Contains $c $r.out $line 'paths line'
  $lines = $r.out -split "`n"
  Assert-True $c ($lines[1] -eq $line) 'paths line right after the header'
  Assert-Exit $c $r.code 0
}

# invalid session ids become "unknown"; bind task= values that leave the board count as none
function T23_sanitize {
  $c = 'T23_sanitize'; $root = New-Case $c
  $board = Join-Path $root 'board'
  Write-File (Join-Path $root 'home\config.txt') "pc=P`ndefault=work`nboard.work=$board`n"
  New-Task $board 'in.md' '안쪽 작업' 'active' 'P' '2026-12-13T10:00' 'x'
  $outside = "---`ntitle: `"바깥 작업`"`nstatus: active`npc: `"Q`"`nupdated: 2026-12-13T11:00`nby_session: ffff0000`nprogress: `"p`"`nnext: `"n`"`n---`n"
  Write-File (Join-Path $root 'outside.md') $outside
  foreach ($bad in '../../evil', 'a b', ('x' * 101)) {
    $r = Invoke-Relay $root 'session-start' (Json $bad 'C:\q') '2026-12-13T15:00'
    Assert-Contains $c $r.out '세션: unknown' "bad id -> unknown ($($bad.Length))"
  }
  $ok = 'Ab_9-' + ('x' * 95)
  $r = Invoke-Relay $root 'session-start' (Json $ok 'C:\q') '2026-12-13T15:00'
  Assert-Contains $c $r.out ('세션: ' + $ok) '100-char id kept'
  $tp = Join-Path $root 'tr.jsonl'
  Write-File $tp ('{"name":"Edit"}' + "`n")
  $abs = (Join-Path $root 'outside.md') -replace '\\', '/'
  foreach ($rel in '../outside.md', 'tasks/../../outside.md', $abs, '/outside.md', '\outside.md') {
    Write-File (Join-Path $root 'home\sessions\sidT.bind') "board=work`ntask=$rel`n"
    Write-File (Join-Path $root 'home\sessions\sidT.seen') '2026-12-01T00:00'
    $r = Invoke-Relay $root 'session-start' (Json 'sidT' 'C:\q') '2026-12-13T15:00'
    Assert-NotContains $c $r.out '바깥 작업' "session-start ignores $rel"
    $r = Invoke-Relay $root 'prompt' (Json 'sidT' 'C:\q') '2026-12-13T15:00'
    Assert-True $c ($r.out.Trim() -eq '') "prompt silent for $rel"
    foreach ($n in 1..2) {
      $r = Invoke-Relay $root 'stop' (StopJson 'sidT' $tp $false) '2026-12-13T15:00'
      Assert-Exit $c $r.code 0
    }
  }
}

# output is UTF-8 without BOM; Korean in the hook input (cwd) comes back intact
function T24_encoding {
  $c = 'T24_encoding'; $root = New-Case $c
  $bw = Join-Path $root 'bw'; $bp = Join-Path $root 'bp'
  Write-File (Join-Path $root 'home\config.txt') "pc=집 노트북`ndefault=ask`nboard.work=$bw`nboard.personal=$bp`nlabel.work=업무`nlabel.personal=개인`n"
  $r = Invoke-Relay $root 'session-start' (Json 'sidE' 'C:\한글 폴더\하위') '2026-12-13T15:00'
  Assert-True $c ($r.outBytes.Length -gt 0) 'has output'
  Assert-True $c (Test-NoBom $r.outBytes) 'stdout has no BOM'
  Assert-True $c ($r.outBytes[0] -eq 0x5B) 'stdout starts with ['
  Assert-Contains $c $r.out 'folder.C:\한글 폴더\하위=' 'korean cwd round-trips'
  Assert-Contains $c $r.out 'PC: 집 노트북' 'korean config value'
  Assert-NotContains $c $r.out ([string][char]0xFFFD) 'no replacement char'
  $lines = $r.out -split "`n"
  Assert-True $c ($lines[0] -eq '[relay-board] PC: 집 노트북 · 세션: sidE') 'ask: line 1'
  Assert-True $c ($lines[1].StartsWith('이 폴더(C:\한글 폴더\하위)는')) 'ask: line 2'
  Assert-True $c ($lines[2].StartsWith('답을 받으면 ')) 'ask: line 3'
  $r = Invoke-Relay $root 'session-start' '{"session_id":"sidE","cwd":"C:\\\ud55c\uae00"}' '2026-12-13T15:00'
  Assert-Contains $c $r.out 'folder.C:\한글=' 'json \u escapes decoded'
  # stderr (Stop block message) too
  $root2 = Setup-Stop 'T24_encoding_stop' 'ffff0000' $false
  $j = StopJson 'sidS-1111' (Join-Path $root2 'none.jsonl') $false
  [void](Invoke-Relay $root2 'stop' $j '2026-12-13T15:00')
  $r2 = Invoke-Relay $root2 'stop' $j '2026-12-13T15:00'
  Assert-Exit $c $r2.code 2
  Assert-True $c (Test-NoBom $r2.errBytes) 'stderr has no BOM'
  Assert-True $c ($r2.errBytes[0] -eq 0x5B) 'stderr starts with ['
  Assert-Contains $c $r2.err '연결되지 않았습니다' 'korean stderr'
}

# T25: scheduled/print-mode runs (entrypoint sdk-cli) and RELAY_BOARD_OFF=1 -> hooks stay silent, never block
function T25_off_switch {
  $c = 'T25_off_switch'
  foreach ($ex in @(@{ RELAY_BOARD_OFF = '1' }, @{ CLAUDE_CODE_ENTRYPOINT = 'sdk-cli' })) {
    $tag = ($ex.Keys | Select-Object -First 1)
    $root = New-Case "${c}_$tag"
    $r = Invoke-Relay $root 'session-start' (Json 'sidO' 'C:\x') '2026-12-13T15:00' $ex
    Assert-True $c ($r.out.Length -eq 0) "$tag : session-start silent"
    $root2 = Setup-Stop "${c}_stop_$tag" 'ffff0000' $false
    $j = StopJson 'sidO-1111' (Join-Path $root2 'none.jsonl') $false
    [void](Invoke-Relay $root2 'stop' $j '2026-12-13T15:00' $ex)
    $r2 = Invoke-Relay $root2 'stop' $j '2026-12-13T15:00' $ex
    Assert-Exit $c $r2.code 0
    Assert-True $c ($r2.err.Length -eq 0) "$tag : stop silent"
  }
  # control: without the switch the same unbound window is blocked
  $root3 = Setup-Stop "${c}_control" 'ffff0000' $false
  $j3 = StopJson 'sidO-2222' (Join-Path $root3 'none.jsonl') $false
  [void](Invoke-Relay $root3 'stop' $j3 '2026-12-13T15:00')
  $r3 = Invoke-Relay $root3 'stop' $j3 '2026-12-13T15:00'
  Assert-Exit $c $r3.code 2
}

# ---------- run ----------
New-Item -ItemType Directory -Force $tmpRoot | Out-Null
foreach ($t in 'T1_no_config', 'T2_summary', 'T3_board_resolve', 'T4_conflict', 'T5_size', 'T14_korean_path', 'T15_quoted', 'T16_broken', 'T_bind_line', 'T_noop_events', 'T_locked_file', 'T_illegal_chars', 'T6_other_window', 'T7_own_update', 'T8_done_elsewhere', 'T8b_unbound', 'T9_active_flag', 'T10_unbound', 'T11_edit_unsaved', 'T12_saved', 'T21_same_minute_saves', 'T13_three_turns', 'T18_bind_resets_counter', 'T19_active_with_unsaved_edit', 'T17_missing_transcript', 'T22_paths_header', 'T23_sanitize', 'T24_encoding', 'T25_off_switch') {
  try { & $t } catch { Fail-Case $t ("exception: " + $_.Exception.Message) }
}
Write-Host ("PASS {0} / FAIL {1}" -f $script:pass, $script:fail)
if ($script:fail -gt 0) { Write-Host ("Failed cases: " + (($script:failedCases | Select-Object -Unique) -join ', ')); exit 1 }
exit 0
