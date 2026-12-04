# Runs the rejoin menu walk's decisions (MenuPlan, through `unsungfield_macro.ahk
# /menutest`) over the menu screenshots in data\testshots\menus\ and compares what
# it would click with the last accepted run, so a change that breaks the walk shows
# up before a real rejoin.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\menus.ps1           # check
#   powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\menus.ps1 -Update   # accept the new results
#
# Each screenshot is one test, on a fresh walk. The macro saves one per screen it
# meets during a rejoin (data\testshots\menus\<screen>.png); any other menu
# screenshot dropped in there counts too. Options for /menutest go in a file
# beside it, <name>.args.txt (say "codeok day=25"); without one: "day=65".
# The screenshots stay out of git (room codes, chat).
#
# Safe while the macro is running: /menutest runs from a copy of the macro in
# %TEMP% (run from its own path it would replace the running one).
param([switch]$Update, [string]$Only = "", [string]$AutoHotkey = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe")
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
$shots = Join-Path $root "data\testshots\menus"
$want = Join-Path $shots "expected"
$now = Join-Path $shots "now"
New-Item -ItemType Directory -Force $want, $now | Out-Null
$files = @(Get-ChildItem $shots -Filter *.png | Where-Object { $_.Name -like "*$Only*" } | Sort-Object Name)
if (-not $files.Count) { Write-Host "no screenshots in $shots yet (the macro saves them during a rejoin)"; exit 1 }

# the copy: the macro, the helper, and the settings (the walk reads "Deploy at" etc.)
$copy = Join-Path $env:TEMP "unsungfield_menutest_copy"
New-Item -ItemType Directory -Force (Join-Path $copy "data") | Out-Null
Copy-Item (Join-Path $root "unsungfield_macro.ahk"), (Join-Path $root "cases.ahk"), (Join-Path $root "unsungfield_helper.ps1") $copy -Force
$ini = Join-Path $root "data\unsungfield_macro.ini"
Copy-Item (Join-Path $root "crafting") $copy -Recurse -Force          # (#Included by the macro)
if (Test-Path $ini) { Copy-Item $ini (Join-Path $copy "data") -Force }
$macro = Join-Path $copy "unsungfield_macro.ahk"

$bad = 0; $new = 0; $i = 0
foreach ($f in $files) {
    $i++
    Write-Progress -Activity "Menu walk on screenshots" -Status $f.Name -PercentComplete (100 * $i / $files.Count)
    $argFile = Join-Path $shots ($f.BaseName + ".args.txt")
    $opts = if (Test-Path $argFile) { @((Get-Content $argFile -Raw).Trim() -split '\s+' | Where-Object { $_ }) } else { @("day=65") }
    $raw = Join-Path $env:TEMP ("unsungfield_menus_" + $PID + ".txt")
    Start-Process $AutoHotkey -ArgumentList (@('/ErrorStdOut', "`"$macro`"", '/menutest') + $opts + @("`"$($f.FullName)`"")) `
        -NoNewWindow -Wait -RedirectStandardOutput $raw
    $out = @(Get-Content $raw -Encoding Default | ForEach-Object { $_ })        # (AutoHotkey writes stdout in the ANSI code page)
    Remove-Item $raw -ErrorAction SilentlyContinue
    $out = @("options: " + ($opts -join " ")) + $out
    $txt = Join-Path $now ($f.BaseName + ".txt")
    [IO.File]::WriteAllLines($txt, [string[]]$out, (New-Object Text.UTF8Encoding $false))
    $exp = Join-Path $want ($f.BaseName + ".txt")
    if ($Update -or -not (Test-Path $exp)) {
        if (-not (Test-Path $exp)) { $new++; Write-Host "new: $($f.Name): $($out[-1])" }
        Copy-Item $txt $exp -Force
        continue
    }
    $diff = Compare-Object @(Get-Content $exp -Encoding UTF8) $out
    if ($diff) {
        $bad++
        Write-Host "DIFFERENT: $($f.Name)  (<= accepted, => now)"
        foreach ($d in $diff) { Write-Host ("   {0} {1}" -f $d.SideIndicator, $d.InputObject) }
    }
}
Write-Progress -Activity "Menu walk on screenshots" -Completed
if ($Update) { Write-Host "accepted the menu walk on $($files.Count) screenshots"; exit 0 }
if ($bad) { Write-Host "menus: $bad of $($files.Count) screenshots give different clicks"; exit 1 }
Write-Host ("menus: all {0} screenshots give the same clicks{1}" -f $files.Count, $(if ($new) { " ($new new ones accepted)" } else { "" }))
exit 0
