# relay-board hook script (Windows PowerShell 5.1). Usage: relay.ps1 <session-start|prompt|stop>
# What it does: reads the task board folder (markdown notes) and its own small state files under
# ~/.relay-board, and prints short text notices for Claude Code. It writes only those state files.
# No network access, no deletion, no changes to the task notes themselves.
# Hook JSON arrives on stdin. Hooks must never break the chat: always exit 0 (only stop may exit 2 on purpose).
$script:Utf8NoBom = New-Object Text.UTF8Encoding $false
try { [Console]::OutputEncoding = $script:Utf8NoBom } catch { }
try { [Console]::InputEncoding = $script:Utf8NoBom } catch { }
$script:Out = New-Object Text.StringBuilder
$script:MaxOut = 8000
$script:MaxItems = 10
$script:MaxField = 60
$script:StaleDays = 7
$script:NoEditLimit = 10

# ---------- messages (lang=ko; add an en set here later) ----------
$script:Msg = @{
  NoConfig  = '[relay-board] 설정이 아직 없어요. 사용자에게 /relay-board:setup 을 실행하도록 안내하세요. (세션: {0})'
  Header    = '[relay-board] PC: {0} · 작업판: {1} (bind: board={3}) · 세션: {2}'
  Active    = '진행 중 (최근순):'
  NoActive  = '진행 중인 작업이 없습니다.'
  More      = '외 {0}건 더 있음 (작업판 폴더에서 확인)'
  Waiting   = '대기 {0}건 ({1}일 이상 손대지 않음 포함)'
  Conflict  = '⚠️ 충돌 사본 의심: {0} (같은 제목 "{1}")'
  Bound     = '이 창의 작업: {0}'
  Rules     = '규칙: relay-board 스킬을 따르세요.'
  Paths     = '설정: {0} · 작업판 폴더: {1} · 연결 파일: {2}'
  AskHead   = '[relay-board] PC: {0} · 세션: {1}'
  AskQ      = '이 폴더({0})는 작업판이 정해지지 않았습니다. 사용자에게 "{1}"라고 물어보세요.'
  AskAdd    = '답을 받으면 {0} 파일 끝에 `folder.{1}=<작업판 키>` 한 줄을 추가하세요. 작업판 키: {2}'
  ChangedHead = '[relay-board] ⚠️ 이 작업이 다른 창에서 갱신됐습니다 — {0} · {1}'
  ChangedProg = '어디까지: {0} / 다음: {1}'
  ChangedTail = '작업 파일({0})을 읽고 최신 상태에서 이어가세요.'
  DoneElse  = '[relay-board] ⚠️ 이 작업이 다른 창에서 완료 처리됨 — {0}. 작업 파일은 done/ 폴더에 있습니다. 사용자에게 알리고 이어갈지 물어보세요.'
  StopUnbound = '[relay-board] 이 창의 작업이 아직 작업판에 연결되지 않았습니다. 스킬 규칙대로 기존 작업 연결 / 새 작업 생성 / 기록 불필요(task=none) 중 하나를 처리하세요. 직전 답변이 사용자에게 질문(승인·선택)했다면 질문을 한 줄로 다시 쓰고 질문 대기용 표시를 쓰세요("닫아도 됩니다" 금지). (세션: {0})'
  StopSave  = '[relay-board] 작업판 저장 필요: {0}를 스킬 규칙대로 갱신한 뒤 답변 끝에 저장 표시를 붙이세요. 직전 답변이 사용자에게 질문(승인·선택)했다면 질문을 한 줄로 다시 쓰고 질문 대기용 표시를 쓰세요("닫아도 됩니다" 금지). (세션: {1})'
  NoBoard   = '[relay-board] 작업판 "{0}"의 폴더 경로(board.{0})가 설정에 없습니다. 사용자에게 /relay-board:setup 을 안내하세요.'
}

# ---------- shared functions ----------
function Get-Now {
  if ($env:RELAY_NOW) { return $env:RELAY_NOW }
  return (Get-Date).ToString('yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture)
}

function Write-Utf8NoBom($path, $text) {
  $dir = Split-Path -Parent $path
  if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
  [IO.File]::WriteAllText($path, $text, $script:Utf8NoBom)
}

function Read-AllText($path) {
  for ($try = 0; $try -lt 2; $try++) {
    $fs = $null
    try {
      $fs = New-Object IO.FileStream($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
      $sr = New-Object IO.StreamReader($fs, $script:Utf8NoBom, $true)
      return $sr.ReadToEnd()
    } catch {
      if ($try -eq 0) { Start-Sleep -Milliseconds 100 }
    } finally { if ($fs) { $fs.Dispose() } }
  }
  return $null
}

function Get-RelayHome {
  if ($env:RELAY_HOME) { return $env:RELAY_HOME }
  return (Join-Path $HOME '.relay-board')
}

# config.txt -> hashtable (keys kept as written); $null if missing/unreadable
function Read-Config($relayHome) {
  $p = Join-Path $relayHome 'config.txt'
  if (-not (Test-Path -LiteralPath $p)) { return $null }
  $text = Read-AllText $p
  if ($null -eq $text) { return $null }
  $cfg = @{}
  $order = @()
  foreach ($line in ($text -split "`r?`n")) {
    $l = $line.Trim([char]0xFEFF).Trim()
    if ($l -eq '' -or $l.StartsWith('#')) { continue }
    $i = $l.IndexOf('=')
    if ($i -lt 1) { continue }
    $k = $l.Substring(0, $i).Trim()
    $cfg[$k] = $l.Substring($i + 1).Trim()
    $order += $k
  }
  $cfg['_order'] = $order   # keys in file order (internal)
  return $cfg
}

function Convert-FrontValue($v) {
  $v = $v.Trim()
  if ($v.Length -ge 2 -and $v.StartsWith('"') -and $v.EndsWith('"')) {
    return $v.Substring(1, $v.Length - 2).Replace('\"', '"')
  }
  $c = $v.IndexOf(' #')
  if ($c -ge 0) { $v = $v.Substring(0, $c).Trim() }
  return $v
}

# task file frontmatter -> hashtable; $null if none/unreadable
function Read-Frontmatter($path) {
  $text = Read-AllText $path
  if ($null -eq $text) { return $null }
  $lines = $text.Trim([char]0xFEFF) -split "`r?`n"
  if ($lines.Count -lt 2 -or $lines[0].Trim() -ne '---') { return $null }
  $fm = @{}
  $closed = $false
  for ($n = 1; $n -lt $lines.Count; $n++) {
    $l = $lines[$n]
    if ($l.Trim() -eq '---') { $closed = $true; break }
    $i = $l.IndexOf(':')
    if ($i -lt 1) { continue }
    $fm[$l.Substring(0, $i).Trim()] = Convert-FrontValue $l.Substring($i + 1)
  }
  if (-not $closed) { return $null }
  return $fm
}

function Normalize-Path($p) {
  if ($null -eq $p) { return '' }
  return $p.Replace('/', '\').TrimEnd('\').ToLowerInvariant()
}

# -> @{key; path; label}, or the string 'ask'
function Resolve-Board($config, $cwd) {
  $cw = Normalize-Path $cwd
  $bestKey = $null; $bestLen = -1
  foreach ($k in $config.Keys) {
    if (-not $k.StartsWith('folder.')) { continue }
    $f = Normalize-Path $k.Substring(7)
    if ($f -eq '') { continue }
    if ($cw -eq $f -or $cw.StartsWith($f + '\')) {
      if ($f.Length -gt $bestLen) { $bestLen = $f.Length; $bestKey = $config[$k] }
    }
  }
  if (-not $bestKey) { $bestKey = $config['default'] }
  if (-not $bestKey -or $bestKey -eq 'ask') { return 'ask' }
  $label = $config["label.$bestKey"]
  if (-not $label) { $label = $bestKey }
  return @{ key = $bestKey; path = $config["board.$bestKey"]; label = $label }
}

function Limit-Text($s, $max) {
  if ($null -eq $s) { return '' }
  if ($s.Length -gt $max) { return $s.Substring(0, $max) + '…' }
  return $s
}

function Add-Out($line) { [void]$script:Out.Append($line).Append("`n") }

# single place that touches hook-input field names
function Read-HookInput {
  $o = @{ session_id = 'unknown'; cwd = ''; source = ''; transcript_path = ''; stop_hook_active = $false }
  try {
    $raw = [Console]::In.ReadToEnd()
    if ($raw) { $raw = $raw.TrimStart([char]0xFEFF) }   # some callers send a byte order mark first
    if ($raw -and $raw.Trim()) {
      $j = $raw | ConvertFrom-Json
      if ($j.session_id) { $o.session_id = [string]$j.session_id }
      if ($j.cwd) { $o.cwd = [string]$j.cwd }
      if ($j.source) { $o.source = [string]$j.source }
      if ($j.transcript_path) { $o.transcript_path = [string]$j.transcript_path }
      if ($j.stop_hook_active) { $o.stop_hook_active = [bool]$j.stop_hook_active }
    }
  } catch { }
  # session id becomes part of file names: anything unexpected is treated as unknown
  if ($o.session_id -cnotmatch '^[A-Za-z0-9_-]{1,100}\z') { $o.session_id = 'unknown' }
  if (-not $o.cwd) { $o.cwd = (Get-Location).Path }
  return $o
}

# bind task= value: must stay inside the board (no "..", no absolute path), otherwise 'none'
function Get-SafeRel($rel) {
  if ($null -eq $rel) { return '' }
  if ($rel.Contains('..') -or $rel.StartsWith('/') -or $rel.StartsWith('\') -or $rel -match '^[A-Za-z]:') { return 'none' }
  return $rel
}

function Flush-Out {
  $text = $script:Out.ToString()
  $cut = $text.Length -gt $script:MaxOut
  if ($cut) { $text = $text.Substring(0, $script:MaxOut - 1) }
  [Console]::Out.Write($text)
  if ($cut) { [Console]::Out.Write("`n") }
  [Console]::Out.Flush()
}

# bind file -> @{boardKey; rel; boardPath; relWin; taskPath}; $null if missing/empty
function Get-BoundTask($cfg, $bindFile) {
  if (-not (Test-Path -LiteralPath $bindFile)) { return $null }
  $bt = Read-AllText $bindFile
  if (-not $bt) { return $null }
  $boardKey = ''; $rel = ''
  foreach ($ln in ($bt -split "`r?`n")) {
    if ($ln.StartsWith('board=')) { $boardKey = $ln.Substring(6).Trim() }
    elseif ($ln.StartsWith('task=')) { $rel = Get-SafeRel $ln.Substring(5).Trim() }
  }
  $boardPath = if ($boardKey) { $cfg["board.$boardKey"] } else { $null }
  $relWin = $rel -replace '/', '\'
  $taskPath = if ($boardPath -and $rel -and $rel -ne 'none') { Join-Path $boardPath $relWin } else { $null }
  return @{ boardKey = $boardKey; rel = $rel; boardPath = $boardPath; relWin = $relWin; taskPath = $taskPath }
}

# ---------- session-start ----------
function Invoke-SessionStart {
  $in = Read-HookInput
  $relayHome = Get-RelayHome
  $cfg = Read-Config $relayHome
  if ($null -eq $cfg) { Add-Out ($script:Msg.NoConfig -f $in.session_id); return }
  $pc = $cfg['pc']; if (-not $pc) { $pc = $env:COMPUTERNAME }
  $sid = $in.session_id

  $b = Resolve-Board $cfg $in.cwd
  if ($b -is [string]) {
    $keys = @(); $labels = @()
    foreach ($k in $cfg['_order']) {
      if ($k.StartsWith('board.')) {
        $bk = $k.Substring(6); $keys += $bk
        $lb = $cfg["label.$bk"]; if (-not $lb) { $lb = $bk }
        $labels += $lb
      }
    }
    $q = if ($labels.Count -ge 2) { ($labels[0..($labels.Count - 2)] -join '인가요, ') + '인가요, ' + $labels[-1] + '인가요?' } else { ($labels -join ', ') + '인가요?' }
    $keyList = ($keys | ForEach-Object { $i = [array]::IndexOf($keys, $_); '{0}={1}' -f $_, $labels[$i] }) -join ', '
    Add-Out ($script:Msg.AskHead -f $pc, $sid)
    Add-Out ($script:Msg.AskQ -f $in.cwd, $q)
    Add-Out ($script:Msg.AskAdd -f (Join-Path $relayHome 'config.txt'), $in.cwd, $keyList)
    return
  }
  if (-not $b.path) { Add-Out ($script:Msg.NoBoard -f $b.key); return }

  $bindFile = Join-Path (Join-Path $relayHome 'sessions') ($sid + '.bind')
  Add-Out ($script:Msg.Header -f $pc, $b.label, $sid, $b.key)
  Add-Out ($script:Msg.Paths -f (Join-Path $relayHome 'config.txt'), $b.path, $bindFile)

  # this window's bound task (resume/compact)
  try {
  if (Test-Path -LiteralPath $bindFile) {
    $bt = Read-AllText $bindFile
    if ($bt) {
      foreach ($ln in ($bt -split "`r?`n")) {
        if ($ln.StartsWith('task=')) {
          $rel = Get-SafeRel $ln.Substring(5).Trim()
          if ($rel -and $rel -ne 'none') {
            $fm = Read-Frontmatter (Join-Path $b.path ($rel -replace '/', '\'))
            $title = if ($fm -and $fm['title']) { $fm['title'] } else { $rel }
            Add-Out ($script:Msg.Bound -f (Limit-Text $title $script:MaxField))
          }
        }
      }
    }
  }
  } catch { }

  # tasks
  $tasks = @()
  $dir = $null
  try { $dir = Join-Path $b.path 'tasks' } catch { }
  if ($dir -and (Test-Path -LiteralPath $dir)) {
    foreach ($f in (Get-ChildItem -LiteralPath $dir -Filter '*.md' -File -ErrorAction SilentlyContinue)) {
      try {
        $fm = Read-Frontmatter $f.FullName
        if ($null -eq $fm -or -not $fm['title']) { continue }
        $tasks += @{ file = $f.Name; fm = $fm }
      } catch { }
    }
  }

  $now = Get-Now
  $cut = ''
  $inv = [Globalization.CultureInfo]::InvariantCulture
  try { $cut = ([datetime]::ParseExact($now, 'yyyy-MM-ddTHH:mm', $inv)).AddDays(-$script:StaleDays).ToString('yyyy-MM-ddTHH:mm', $inv) } catch { }

  $active = @(); $waiting = 0
  foreach ($t in $tasks) {
    $st = $t.fm['status']
    $upd = [string]$t.fm['updated']
    if ($st -eq 'waiting') { $waiting++ }
    elseif ($st -eq 'active') {
      if ($cut -and $upd -and ([string]::CompareOrdinal($upd, $cut) -le 0)) { $waiting++ } else { $active += $t }
    }
  }
  $active = @($active | Sort-Object { [string]$_.fm['updated'] } -Descending)

  if ($active.Count -gt 0) {
    Add-Out $script:Msg.Active
    $n = 0
    foreach ($t in $active) {
      if ($n -ge $script:MaxItems) { break }
      $n++
      try {
        $upd = [string]$t.fm['updated']
        $when = $upd
        if ($upd -match '^\d{4}-(\d{2})-(\d{2})T(\d{2}:\d{2})') { $when = '{0}/{1} {2}' -f $Matches[1], $Matches[2], $Matches[3] }
        $next = Limit-Text $t.fm['next'] $script:MaxField
        if (-not $next) { $next = Limit-Text $t.fm['progress'] $script:MaxField }
        Add-Out ('{0}. {1} | {2} · {3} | 다음: {4} (tasks/{5})' -f $n, (Limit-Text $t.fm['title'] $script:MaxField), $t.fm['pc'], $when, $next, $t.file)
      } catch { }
    }
    if ($active.Count -gt $script:MaxItems) { Add-Out ($script:Msg.More -f ($active.Count - $script:MaxItems)) }
  } else {
    Add-Out $script:Msg.NoActive
  }
  if ($waiting -gt 0) { Add-Out ($script:Msg.Waiting -f $waiting, $script:StaleDays) }

  # conflict copies: same title in 2+ files
  $groups = @{}
  foreach ($t in $tasks) {
    $ti = $t.fm['title']
    if (-not $groups.ContainsKey($ti)) { $groups[$ti] = @() }
    $groups[$ti] += $t.file
  }
  foreach ($ti in ($groups.Keys | Sort-Object)) {
    if ($groups[$ti].Count -ge 2) {
      $names = ($groups[$ti] | Sort-Object | ForEach-Object { 'tasks/' + $_ }) -join ', '
      Add-Out ($script:Msg.Conflict -f $names, (Limit-Text $ti $script:MaxField))
    }
  }

  Add-Out $script:Msg.Rules
}

# ---------- prompt: notice when the bound task changed in another window ----------
function Invoke-Prompt {
  $in = Read-HookInput
  $relayHome = Get-RelayHome
  $cfg = Read-Config $relayHome
  if ($null -eq $cfg) { return }
  $sdir = Join-Path $relayHome 'sessions'
  $sid = $in.session_id
  $bindFile = Join-Path $sdir ($sid + '.bind')
  if (-not (Test-Path -LiteralPath $bindFile)) { return }
  $bd = Get-BoundTask $cfg $bindFile
  if (-not $bd -or -not $bd.rel -or $bd.rel -eq 'none' -or -not $bd.boardPath) { return }
  $boardPath = $bd.boardPath; $rel = $bd.rel; $relWin = $bd.relWin; $taskPath = $bd.taskPath
  $seenFile = Join-Path $sdir ($sid + '.seen')
  $seen = $null
  if (Test-Path -LiteralPath $seenFile) {
    $seen = Read-AllText $seenFile
    if ($null -ne $seen) { $seen = $seen.Trim([char]0xFEFF).Trim() }
  }

  if (-not (Test-Path -LiteralPath $taskPath)) {
    $doneP = Join-Path (Join-Path $boardPath 'done') (Split-Path -Leaf $relWin)
    if ((Test-Path -LiteralPath $doneP) -and $seen -ne 'done') {
      Add-Out ($script:Msg.DoneElse -f $rel)
      Write-Utf8NoBom $seenFile 'done'
    }
    return
  }
  $fm = Read-Frontmatter $taskPath
  if ($null -eq $fm) { return }
  $upd = [string]$fm['updated']
  if (-not $upd -or $upd -eq $seen) { return }
  $own = $sid.Substring(0, [Math]::Min(8, $sid.Length))
  # no .seen yet = first prompt of this window: remember silently (session-start already showed the state)
  if ($null -ne $seen -and $fm['by_session'] -ne $own) {
    $when = $upd
    if ($upd -match '^\d{4}-(\d{2})-(\d{2})T(\d{2}:\d{2})') { $when = '{0}/{1} {2}' -f $Matches[1], $Matches[2], $Matches[3] }
    $prog = Limit-Text $fm['progress'] $script:MaxField
    $nxt = Limit-Text $fm['next'] $script:MaxField
    Add-Out ($script:Msg.ChangedHead -f $fm['pc'], $when)
    Add-Out ($script:Msg.ChangedProg -f $prog, $nxt)
    Add-Out ($script:Msg.ChangedTail -f $rel)
  }
  Write-Utf8NoBom $seenFile $upd
}
# ---------- stop: make sure the board gets saved ----------
$script:StopCode = 0
function Write-Stderr($text) {
  [Console]::Error.WriteLine($text)
  [Console]::Error.Flush()
}
function Read-State($file) {
  $h = @{}
  if (Test-Path -LiteralPath $file) {
    $tx = Read-AllText $file
    if ($tx) {
      foreach ($l in ($tx -split "`r?`n")) {
        $i = $l.IndexOf('=')
        if ($i -gt 0) { $h[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1).Trim() }
      }
    }
  }
  return $h
}
function Save-State($file, $st) {
  $sb = New-Object Text.StringBuilder
  foreach ($k in 'turns', 'saved', 'offset', 'mode') {
    if ($null -ne $st[$k] -and "$($st[$k])" -ne '') { [void]$sb.Append($k).Append('=').Append([string]$st[$k]).Append("`n") }
  }
  if ($sb.Length -eq 0) { [void]$sb.Append("`n") }
  Write-Utf8NoBom $file $sb.ToString()
}
# bytes after the stored offset (or last 64KB) contain an edit tool call? sets $st.offset
function Test-NewEdits($tp, $st) {
  $found = $false
  if (-not $tp -or -not (Test-Path -LiteralPath $tp)) { return $false }
  $fs = $null
  try {
    $fs = New-Object IO.FileStream($tp, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $size = $fs.Length
    $start = 0
    if ($st.ContainsKey('offset') -and "$($st['offset'])" -match '^\d+$') {
      $o = [int64]$st['offset']
      if ($o -le $size) { $start = $o }
    } else {
      $start = [Math]::Max(0, $size - 65536)
    }
    $len = [int]($size - $start)
    if ($len -gt 0) {
      [void]$fs.Seek($start, [IO.SeekOrigin]::Begin)
      $buf = New-Object byte[] $len
      $n = 0
      while ($n -lt $len) { $r = $fs.Read($buf, $n, $len - $n); if ($r -le 0) { break }; $n += $r }
      $text = $script:Utf8NoBom.GetString($buf, 0, $n)
      if ($text -match '"name"\s*:\s*"(Edit|Write|NotebookEdit|MultiEdit)"') { $found = $true }
    }
    $st['offset'] = $size
  } catch { } finally { if ($fs) { $fs.Dispose() } }
  return $found
}
# "<last write time in ticks>-<size in bytes>" of the file; $null if it can't be read
function Get-SaveStamp($path) {
  try {
    $fi = New-Object IO.FileInfo($path)
    if (-not $fi.Exists) { return $null }
    return ('{0}-{1}' -f $fi.LastWriteTimeUtc.Ticks, $fi.Length)
  } catch { return $null }
}
function Invoke-Stop {
  $in = Read-HookInput
  if ($in.stop_hook_active -eq $true) { return }
  $relayHome = Get-RelayHome
  $cfg = Read-Config $relayHome
  if ($null -eq $cfg) { return }
  $sdir = Join-Path $relayHome 'sessions'
  $sid = $in.session_id
  $stateFile = Join-Path $sdir ($sid + '.state')
  $st = Read-State $stateFile
  $turns = 0
  if ("$($st['turns'])" -match '^\d+$') { $turns = [int]$st['turns'] }

  $bd = Get-BoundTask $cfg (Join-Path $sdir ($sid + '.bind'))
  if (-not $bd) {
    if ($st['mode'] -eq 'bound') { $turns = 0 }
    $st['mode'] = 'unbound'
    $turns++
    if ($turns -ge 2) {
      $st['turns'] = 0; Save-State $stateFile $st
      Write-Stderr ($script:Msg.StopUnbound -f $sid)
      $script:StopCode = 2
    } else {
      $st['turns'] = $turns; Save-State $stateFile $st
    }
    return
  }
  if ($bd.rel -eq 'none' -or -not $bd.taskPath) { return }
  if (-not (Test-Path -LiteralPath $bd.taskPath)) { return }   # moved to done/ (or gone)
  $fm = Read-Frontmatter $bd.taskPath
  if ($null -eq $fm) { return }
  # saved = file changed since the last recognised save AND written by this window
  # (file write time + size, not the minute-precision `updated`, so two saves in one minute both count)
  $stamp = Get-SaveStamp $bd.taskPath
  $own = $sid.Substring(0, [Math]::Min(8, $sid.Length))
  if ($stamp -and $stamp -ne $st['saved'] -and $fm['by_session'] -eq $own) {
    $st['saved'] = $stamp; $st['turns'] = 0
    [void](Test-NewEdits $in.transcript_path $st)
    Save-State $stateFile $st
    return
  }
  if ($st['mode'] -eq 'unbound') { $turns = 0 }
  $st['mode'] = 'bound'
  $turns++
  $edited = Test-NewEdits $in.transcript_path $st
  if ($edited -or $turns -ge $script:NoEditLimit) {
    $st['turns'] = 0; Save-State $stateFile $st
    Write-Stderr ($script:Msg.StopSave -f $bd.taskPath, $sid)
    $script:StopCode = 2
  } else {
    $st['turns'] = $turns; Save-State $stateFile $st
  }
}
# ---------- dispatch ----------
# Off for scheduled/print-mode runs (claude -p sets entrypoint sdk-cli) and when RELAY_BOARD_OFF=1.
if ($env:RELAY_BOARD_OFF -eq '1' -or $env:CLAUDE_CODE_ENTRYPOINT -eq 'sdk-cli') { exit 0 }
$ev = $args[0]
try {
  switch ($ev) {
    'session-start' { try { Invoke-SessionStart } finally { Flush-Out } }
    'prompt' { try { Invoke-Prompt } finally { Flush-Out } }
    'stop'   { try { Invoke-Stop } catch { $script:StopCode = 0 } }
  }
} catch { }
exit $script:StopCode
