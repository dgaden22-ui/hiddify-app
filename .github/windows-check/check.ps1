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
Add-Type -Namespace Win -Name Mouse -MemberDefinition '[DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, System.UIntPtr e);'
# at the place on the 1024 x 768 screen of the runner, where the window always opens the same
function Click([int] $x, [int] $y) {
  [System.Windows.Forms.Cursor]::Position = [System.Drawing.Point]::new($x, $y)
  Start-Sleep -Milliseconds 300
  [Win.Mouse]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 80
  [Win.Mouse]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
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
Copy-Item "$here\route_rule.proto" $data
Write-Host "new version: $((Get-Item "$dir\DgadenVPN.exe").VersionInfo.ProductVersion)"
Start-Process "$dir\DgadenVPN.exe"
Start-Sleep 25
Shot '2-new'
Check 'the app is running' ([bool](Get-Process DgadenVPN -ErrorAction SilentlyContinue)) $true
# the app itself, as its user: a profile from a link, the rules, and a connection in VPN mode
function App { $r = & "$dir\HiddifyCore.exe" app --app-dir $data @args 2>&1 | Out-String; Write-Host "app $args -> $r"; $r }
function CheckRoutes([string] $by) {
  $ip = 'http://203.0.113.7/'
  $google = '--resolve', 'www.google.com:80:203.0.113.8', 'http://www.google.com/'
  $get = '-s', '--noproxy', '*', '-m', '8'
  Check "$by`: chrome.exe goes through Germany" (& "$work\chrome.exe" @get $ip) 'GERMANY'
  Check "$by`: another program goes through Singapore" (& "$work\other.exe" @get $ip) 'SINGAPORE'
  Check "$by`: google.com goes through Germany" (& "$work\other.exe" @get @google) 'GERMANY'
  Check "$by`: a direct program bypasses both" (& "$work\direct.exe" @get $ip) ''
}
$work = New-Item -ItemType Directory -Force -Path (Join-Path $env:RUNNER_TEMP 'core')
foreach ($n in 'chrome', 'other', 'direct') { Copy-Item "$env:SystemRoot\System32\curl.exe" "$work\$n.exe" }
$servers = Start-Process python "`"$here\servers.py`"" -PassThru -WindowStyle Hidden
try {
  Start-Process "$dir\DgadenVPN.exe" 'hiddify://import/http://127.0.0.1:21003/profile.json#Test'
  Start-Sleep 8
  Shot '3-link'
  Click 762 416 # OK
  Start-Sleep 8
  Shot '4-profile'
  App profiles | Out-Null
  App mode vpn | Out-Null
  # not waited for: it answers once a ping through the servers works, and these answer no pings
  $connect = Start-Process "$dir\HiddifyCore.exe" "app --app-dir `"$data`" connect" -PassThru -WindowStyle Hidden
  Start-Sleep 30
  App status | Out-Null
  App proxies | Out-Null
  App proxy '🇸🇬 Сингапур' | Out-Null
  Start-Sleep 3
  CheckRoutes 'app'
  Shot '5-connected'
  App disconnect | Out-Null
  Start-Sleep 4
  Shot '6-disconnected'
  Get-Process | Where-Object Path -like "$dir*" | Format-Table Name, Id, Path | Out-String | Write-Host
  Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000 } -ErrorAction SilentlyContinue |
    Where-Object Message -match 'DgadenVPN|Hiddify' | ForEach-Object { $failed.Add('crash'); Write-Host "FAIL crash: $($_.Message)" }
  Get-ChildItem $data -Recurse -Filter *.log -ErrorAction SilentlyContinue | Copy-Item -Destination $out -ErrorAction SilentlyContinue
} finally {
  Get-Process | Where-Object Path -like "$dir*" | Stop-Process -Force -ErrorAction SilentlyContinue
  Stop-Process $servers -Force
}
if ($failed.Count) { throw "failed: $($failed -join '; ')" }
# curl of the direct program fails on purpose, and its exit code would be the step's
exit 0
