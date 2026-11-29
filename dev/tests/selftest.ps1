# Runs `unsungfield_macro.ahk /test` and compares its output with
# selftest.expected.txt, apart from what changes from run to run (the detailed
# log's time stamps and the Discord messages' "timestamp").
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\selftest.ps1           # check
#   powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\selftest.ps1 -Update   # accept the new output
#
# Exit code 0 = same as expected, 1 = different (the differences are printed).
param(
    [switch]$Update,
    [string]$AutoHotkey = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$macro = Join-Path (Split-Path -Parent (Split-Path -Parent $here)) "unsungfield_macro.ahk"   # (dev\tests\ -> the macro two folders up)
$expected = Join-Path $here "selftest.expected.txt"
$raw = Join-Path $env:TEMP ("unsungfield_selftest_" + $PID + ".txt")

Start-Process $AutoHotkey -ArgumentList '/ErrorStdOut', "`"$macro`"", '/test' -NoNewWindow -Wait -RedirectStandardOutput $raw
$lines = @(Get-Content $raw -Encoding Default |                          # (AutoHotkey writes stdout in the ANSI code page)
    Where-Object { $_ -notmatch '^\d\d:\d\d:\d\d\.\d+ ' } |              # detailed-log lines (times, ms)
    ForEach-Object { $_ -replace '"timestamp":"[^"]*"', '"timestamp":"-"' })
Remove-Item $raw -ErrorAction SilentlyContinue

if (-not ($lines -match '^trace ok$')) { Write-Host "the detailed log's own test failed:"; $lines -match 'TRACE PROBLEMS|missing:|LEAKED' | Write-Host }

if ($Update -or -not (Test-Path $expected)) {
    [System.IO.File]::WriteAllLines($expected, [string[]]$lines, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "wrote $expected ($($lines.Count) lines)"
    exit 0
}
$want = @(Get-Content $expected -Encoding UTF8)
$diff = Compare-Object $want $lines
if (-not $diff) { Write-Host "self test: same as expected ($($lines.Count) lines)"; exit 0 }
Write-Host "self test: DIFFERENT (<= expected, => now)"
foreach ($d in $diff) {
    $t = $d.InputObject
    if ($t.Length -gt 300) { $t = $t.Substring(0, 300) + " ..." }
    Write-Host ($d.SideIndicator + " " + $t)
}
exit 1
