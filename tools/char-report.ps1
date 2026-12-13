# tools/char-report.ps1
# One Markdown file per character from what Outrider saved (Modules/Dossier.lua
# plus the spellbook, professions, inventory and quest history it already keeps).
# Read-only: reads WTF\...\SavedVariables\Outrider.lua, writes reports\<Name>-<Realm>.md
# (reports\ stays on this PC: .gitignore). SavedVariables reach the disk at /reload or logout.
#   powershell -ExecutionPolicy Bypass -File tools/char-report.ps1            every character
#   ... -Name Jekkar                                                           only names containing "Jekkar"
param([string]$Name = '')
. "$PSScriptRoot\common.ps1"

$cfg = Get-OarConfig
$svDir = Get-SavedVariablesDir $cfg
$file = if ($svDir) { Join-Path $svDir 'Outrider.lua' } else { $null }
if (-not $file -or -not (Test-Path $file)) {
  Write-Host "No Outrider.lua saved yet: log in with Outrider, then /reload or log out." -ForegroundColor Yellow
  exit 1
}
$root = Split-Path $PSScriptRoot -Parent
$out = Join-Path $root 'reports'
if (-not (Test-Path $out)) { New-Item -ItemType Directory -Path $out | Out-Null }
$quests = Join-Path $root 'private\Outrider_Data_Quests\Data.lua'
if (-not (Test-Path $quests)) { $quests = '' }
Write-Host ("Outrider.lua written " + (Format-Age (Get-Item $file).LastWriteTime))
$code = Invoke-OarLua @('tools/char_report.lua', $file, $out, $quests, $Name)
exit $code
