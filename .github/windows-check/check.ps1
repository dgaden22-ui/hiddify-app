# Installs the release over the previous one on a clean Windows, starts it, takes screenshots, and
# checks on the installed core that a rule sends one program through the server it names.
param([Parameter(Mandatory)] [string] $Tag, [string] $PreviousTag = 'draft')
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$out = New-Item -ItemType Directory -Force -Path (Join-Path $PWD 'check-out')
$failed = [System.Collections.Generic.List[string]]::new()
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Shot([string] $name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = [System.Drawing.Bitmap]::new($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $file = Join-Path $out "$name.jpg"
  $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Jpeg); $g.Dispose(); $bmp.Dispose()
  # in the log too, for a reader who cannot download artifacts
  Write-Host "SHOT $name $([Convert]::ToBase64String([IO.File]::ReadAllBytes($file)))"
}
function Check([string] $what, $got, $want) {
  $ok = "$got" -eq "$want"
  Write-Host ("{0} {1}: got '{2}', want '{3}'" -f ($ok ? 'PASS' : 'FAIL'), $what, $got, $want)
  if (-not $ok) { $failed.Add($what) }
}
function Install([string] $tag) {
  gh release download $tag -R $env:GITHUB_REPOSITORY -p 'DgadenVPN-Windows-Setup-x64.exe' -D "setup-$tag"
  $p = Start-Process "setup-$tag\DgadenVPN-Windows-Setup-x64.exe" '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
  Check "setup of $tag exits cleanly" $p.ExitCode 0
}
$dir = "$env:ProgramFiles\DgadenVPN"
$data = "$env:APPDATA\Dgaden\DgadenVPN"
New-Item -ItemType Directory -Force -Path $data | Out-Null
'{"flutter.intro_completed":true,"flutter.locale":"ru"}' | Set-Content "$data\shared_preferences.json"

Install $PreviousTag
$old = Start-Process "$dir\DgadenVPN.exe" -PassThru
Start-Sleep 15
Shot '1-previous'
Write-Host "previous version: $((Get-Item "$dir\DgadenVPN.exe").VersionInfo.ProductVersion)"
Get-Process DgadenVPN -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 2

Install $Tag
Write-Host "new version: $((Get-Item "$dir\DgadenVPN.exe").VersionInfo.ProductVersion)"
Start-Process "$dir\DgadenVPN.exe"
Start-Sleep 25
Shot '2-new'
Check 'the app is running' ([bool](Get-Process DgadenVPN -ErrorAction SilentlyContinue)) $true
Start-Process "$dir\DgadenVPN.exe" "`"$here\profile.json`""
Start-Sleep 8
Shot '3-profile'
Get-Process | Where-Object Path -like "$dir*" | Format-Table Name, Id, Path | Out-String | Write-Host
Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000 } -ErrorAction SilentlyContinue |
  Where-Object Message -match 'DgadenVPN|Hiddify' | ForEach-Object { $failed.Add('crash'); Write-Host "FAIL crash: $($_.Message)" }
Copy-Item "$data\*.log" $out -ErrorAction SilentlyContinue
Get-Process | Where-Object Path -like "$dir*" | Stop-Process -Force

# the routing, in VPN mode; the servers answer every request with their own name
$work = New-Item -ItemType Directory -Force -Path (Join-Path $env:RUNNER_TEMP 'core')
$servers = Start-Process python "`"$here\servers.py`"" -PassThru -WindowStyle Hidden
foreach ($n in 'chrome', 'other', 'direct') { Copy-Item "$env:SystemRoot\System32\curl.exe" "$work\$n.exe" }
$core = Start-Process "$dir\HiddifyCore.exe" "run -c `"$here\profile.json`" -d `"$here\settings.json`"" -WorkingDirectory $work `
  -PassThru -WindowStyle Hidden -RedirectStandardOutput "$out\core.log" -RedirectStandardError "$out\core-err.log"
try {
  Start-Sleep 15
  Get-NetAdapter | Format-Table Name, InterfaceDescription, Status | Out-String | Write-Host
  $ip = 'http://203.0.113.7/'
  $google = '--resolve', 'www.google.com:80:203.0.113.8', 'http://www.google.com/'
  $get = '-s', '--noproxy', '*', '-m', '8'
  Check 'chrome.exe goes through Germany' (& "$work\chrome.exe" @get $ip) 'GERMANY'
  Check 'another program goes through Singapore' (& "$work\other.exe" @get $ip) 'SINGAPORE'
  Check 'google.com goes through Germany' (& "$work\other.exe" @get @google) 'GERMANY'
  Check 'a direct program bypasses both' (& "$work\direct.exe" @get $ip) ''
} finally {
  Get-Process | Where-Object Path -like "$dir*" | Stop-Process -Force
  Stop-Process $servers -Force
}
Get-Content "$out\core-err.log", "$out\core.log" -Tail 25
if ($failed.Count) { throw "failed: $($failed -join '; ')" }
# curl of the direct program fails on purpose, and its exit code would be the step's
exit 0
