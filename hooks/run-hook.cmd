: << 'CMDBLOCK'
@echo off
REM Cross-platform polyglot wrapper (same technique as the superpowers plugin).
REM Windows: cmd runs this batch part and calls built-in PowerShell 5.1.
REM Unix: sh runs it as a script (":" is a no-op) and execs scripts/relay.sh.
REM Usage: run-hook.cmd <event>   (session-start | prompt | stop)
REM stdin is inherited by the child process.

if "%~1"=="" (
    echo run-hook.cmd: missing event name >&2
    exit /b 1
)

powershell -NoLogo -NonInteractive -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0..\scripts\relay.ps1" %1
exit /b %ERRORLEVEL%
CMDBLOCK

# Unix: split $0 on its last / (no dirname fork) and run the sh script.
case "$0" in
  */*) SCRIPT_DIR="${0%/*}" ;;
  *) SCRIPT_DIR="." ;;
esac
exec sh "${SCRIPT_DIR}/../scripts/relay.sh" "$1"
