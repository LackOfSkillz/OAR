# tools/snapshot-shortcut.ps1
# Puts an "Outrider Snapshot" shortcut on the desktop. Double-click it, pick a
# character, click Save snapshot: a Markdown file with the character record and
# the Review's what-to-fix list lands in Downloads (tools/snapshot_app.pyw).
#   powershell -ExecutionPolicy Bypass -File tools/snapshot-shortcut.ps1
. "$PSScriptRoot\common.ps1"
$root = Get-RepoRoot
$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python) { Write-Host "No Python found: install it first (Setup.cmd does)." -ForegroundColor Red; exit 1 }
$pythonw = Join-Path (Split-Path $python -Parent) 'pythonw.exe'
if (-not (Test-Path $pythonw)) { $pythonw = $python }
$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Outrider Snapshot.lnk'
$sh = New-Object -ComObject WScript.Shell
$sc = $sh.CreateShortcut($lnk)
$sc.TargetPath = $pythonw
$sc.Arguments = '"' + (Join-Path $root 'tools\snapshot_app.pyw') + '"'
$sc.WorkingDirectory = $root
$sc.Description = 'Save an Outrider character snapshot into Downloads'
$icon = Join-Path $root 'art\outrider.ico'
if (Test-Path $icon) { $sc.IconLocation = $icon }
$sc.Save()
Write-Host "Shortcut ready: $lnk"
