# Runs every detector of unsungfield_helper.ps1 (tree skills, skill popup, hotbar,
# counts, tree tabs, day panel, MAIN MENU, full-screen reads) over the screenshots
# in data\testshots\ and compares what they read with the last accepted run, so a
# change that breaks a detector shows up before it reaches a real run.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\screens.ps1           # check
#   powershell -NoProfile -ExecutionPolicy Bypass -File dev\tests\screens.ps1 -Update   # accept the new reads
#
# The screenshots and the accepted reads stay in data\testshots\ (kept out of git:
# they show chat and room codes). Exit code 0 = all the same, 1 = something differs.
# It doesn't start the macro, so it's safe to run while the macro is running.
param([switch]$Update, [string]$Only = "")
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
$helper = Join-Path $root "unsungfield_helper.ps1"
$shots = Join-Path $root "data\testshots"
$want = Join-Path $shots "expected"
$now = Join-Path $shots "now"
New-Item -ItemType Directory -Force $want, $now | Out-Null
$files = @(Get-ChildItem $shots -Filter *.png | Where-Object { $_.Name -like "*$Only*" } | Sort-Object Name)
if (-not $files.Count) { Write-Host "no screenshots in $shots"; exit 1 }

$bad = 0; $new = 0; $i = 0
foreach ($f in $files) {
    $i++
    Write-Progress -Activity "Reading screenshots" -Status $f.Name -PercentComplete (100 * $i / $files.Count)
    $txt = Join-Path $now ($f.BaseName + ".txt")
    $out = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $helper -ImagePath $f.FullName -All 2>&1 | ForEach-Object { "$_" })
    [IO.File]::WriteAllLines($txt, [string[]]$out, (New-Object Text.UTF8Encoding $false))
    $exp = Join-Path $want ($f.BaseName + ".txt")
    if ($Update -or -not (Test-Path $exp)) {
        if (-not (Test-Path $exp)) { $new++ }
        Copy-Item $txt $exp -Force
        continue
    }
    $diff = Compare-Object @(Get-Content $exp -Encoding UTF8) $out
    if ($diff) {
        $bad++
        Write-Host "DIFFERENT: $($f.Name)  (<= accepted, => now)"
        # the section each changed line is in
        $sec = @{}; $cur = ""
        foreach ($l in (@(Get-Content $exp -Encoding UTF8) + $out)) { if ($l -match '^\[.+\]$') { $cur = $l } else { $sec[$l] = $cur } }
        foreach ($d in $diff | Select-Object -First 12) {
            $t = $d.InputObject; if ($t.Length -gt 160) { $t = $t.Substring(0, 160) + " ..." }
            Write-Host ("   {0} {1,-22} {2}" -f $d.SideIndicator, $sec[$d.InputObject], $t)
        }
        if ($diff.Count -gt 12) { Write-Host "   ... $($diff.Count - 12) more" }
    }
}
Write-Progress -Activity "Reading screenshots" -Completed
if ($Update) { Write-Host "accepted the reads of $($files.Count) screenshots"; exit 0 }
if ($bad) { Write-Host "screens: $bad of $($files.Count) screenshots read differently"; exit 1 }
Write-Host ("screens: all {0} screenshots read the same{1}" -f $files.Count, $(if ($new) { " ($new new ones accepted)" } else { "" }))
exit 0
