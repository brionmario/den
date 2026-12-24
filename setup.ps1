<#
Set Den up on a Windows computer, from this folder. In PowerShell:

  powershell -ExecutionPolicy Bypass -File setup.ps1

It looks for what the server needs, asks before it installs anything, builds Den in a browser
and starts the server. Run it again to update Den after "git pull"; your settings are kept.
With -NoStart it gets everything ready, but doesn't start the server.

setup.sh does the same on a Mac or Linux: change the two together.
Only plain ASCII in here: Windows' own PowerShell misreads anything else.
#>
param([switch]$NoStart)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

function Say($words) { Write-Host "`n$words" }
function Fail($words) { Write-Host "`n$words" -ForegroundColor Red; exit 1 }
function Have($name) { [bool](Get-Command $name -CommandType Application -ErrorAction SilentlyContinue) }

# Yes only when someone is there to say so.
function Agree($question) {
  if ([Console]::IsInputRedirected) { return $false }
  return (Read-Host "$question [y/N]") -match '^[yY]'
}

# Install it with winget, if they agree. Whether it worked is for the caller to check.
function Offer($name, $why, $package) {
  Say "$name is missing. $why"
  if (-not (Have 'winget') -or -not (Agree "Install it now with `"winget install $package`"?")) { return }
  & winget install --exact --id $package --source winget | Out-Host
  # This window doesn't know yet where it went.
  $env:Path = (@($env:Path) + @('Machine', 'User' | ForEach-Object { [Environment]::GetEnvironmentVariable('Path', $_) }) | Where-Object { $_ }) -join ';'
}

# A program's exit code, whatever it prints. 1 when it can't start.
function Test-Run($program, $arguments) {
  try { & $program @arguments 2>&1 | Out-Null; return $LASTEXITCODE -eq 0 } catch { return $false }
}

# How to start Python 3.9 or later here, or nothing. "python" can also be a link to Microsoft's store, so it is tried.
function Find-Python {
  $check = 'import sys; sys.exit(sys.version_info < (3, 9))'
  if ((Have 'python') -and (Test-Run 'python' @('-c', $check))) { return 'python' }
  if ((Have 'py') -and (Test-Run 'py' @('-3', '-c', $check))) { return 'py -3' }
}

function Test-Node {
  if (-not (Have 'node') -or -not (Have 'npm')) { return $false }
  return Test-Run 'node' @('-e', 'const [a, b] = process.versions.node.split(String.fromCharCode(46)).map(Number); process.exit(a > 20 || (a === 20 && b >= 9) ? 0 : 1)')
}

# Whether web\out is there and newer than everything it is made from.
function Test-Built {
  $page = Get-Item -LiteralPath 'web\out\index.html' -ErrorAction SilentlyContinue
  if (-not $page) { return $false }
  $newer = Get-ChildItem -LiteralPath 'web' -Force |
    Where-Object { $_.Name -notin 'node_modules', 'out', '.next' } |
    ForEach-Object { if ($_.PSIsContainer) { Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force } else { $_ } } |
    Where-Object { $_.Name -ne 'next-env.d.ts' -and $_.Extension -ne '.tsbuildinfo' -and $_.LastWriteTime -gt $page.LastWriteTime } |
    Select-Object -First 1
  return -not $newer
}

function Build-Pages {
  if (Test-Built) { return }
  if (-not (Test-Node)) { Offer 'Node.js 20.9 or later' 'It builds Den in a browser and the admin pages.' 'OpenJS.NodeJS.LTS' }
  if (-not (Test-Node)) { Fail 'Install Node.js 20.9 or later from https://nodejs.org, then run this again in a new window.' }
  Say 'Building Den in a browser (about a minute the first time)...'
  $log = Join-Path ([IO.Path]::GetTempPath()) 'den-web.log'
  Push-Location 'web'
  # Through cmd, since PowerShell takes a warning from npm for an error.
  try { & cmd /d /c "(npm ci --no-audit --no-fund && npm run build) > `"$log`" 2>&1"; $code = $LASTEXITCODE } finally { Pop-Location }
  if ($code -ne 0) {
    Get-Content -LiteralPath $log -Tail 15 | Write-Host
    Fail "Couldn't build it. The full log is in $log"
  }
  Remove-Item -LiteralPath $log
}

if (-not (Find-Python)) { Offer 'Python 3.9 or later' 'The server runs on it.' 'Python.Python.3.13' }
$python = Find-Python
if (-not $python) { Fail 'Install Python 3.9 or later from https://www.python.org/downloads/, then run this again in a new window.' }
if (-not (Have 'ffmpeg')) {
  Offer 'ffmpeg (you can do without)' "It converts videos that a browser can't play, such as AVI and most MKV, while you watch." 'Gyan.FFmpeg'
  if (-not (Have 'ffmpeg')) { Say "Going on without ffmpeg. Those videos play in Den's apps, but not in a browser." }
}
Build-Pages
if ($NoStart) { Say "Den is ready. To start it, open `"Start Den Server.bat`" in the server folder."; exit 0 }

Say "Starting the server. Keep this window open while you watch. Next time, open `"Start Den Server.bat`" in the server folder."
Write-Host 'If Windows asks, allow Python on private networks, or no other device can reach it.'
Write-Host 'To watch, open the address it shows in a browser on any device at home and type the code.'
$program, $first = $python -split ' '
& $program @(@($first) + 'server\den_server.py' | Where-Object { $_ })
exit $LASTEXITCODE
