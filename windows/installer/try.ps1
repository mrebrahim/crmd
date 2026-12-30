# On the build machine: is what the user downloads a program that opens on the
# sign-in page, once at a time, and goes over an older copy?
$ErrorActionPreference = 'Stop'
$setup = (Get-ChildItem build\setup\*.exe)[0].FullName
$exe = "$env:LOCALAPPDATA\Programs\Zabonak\Zabonak.exe"
$log = "$env:LOCALAPPDATA\Zabonak\Zabonak\zabonak.log"
New-Item -ItemType Directory -Force build\seen | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Install {
  $p = Start-Process $setup '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait
  if ($p.ExitCode) { throw "Setup ended with $($p.ExitCode)" }
}

function Shown { if (Test-Path $log) { @(Select-String -SimpleMatch 'shown signedIn=False' $log).Count } else { 0 } }

function Open([int]$time) {
  $p = Start-Process $exe -PassThru
  foreach ($i in 1..60) {
    Start-Sleep 1
    if ($p.HasExited) { throw "It closed by itself: $($p.ExitCode)" }
    if ((Shown) -ge $time) { break }
  }
  Start-Sleep 5
  if ($p.HasExited) { throw "It closed by itself: $($p.ExitCode)" }
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $shot = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  [System.Drawing.Graphics]::FromImage($shot).CopyFromScreen(0, 0, 0, 0, $shot.Size)
  $shot.Save("$PWD\build\seen\$time.png")
  if ((Shown) -ne $time) { throw "Opened $(Shown) times, not $time" }

  # A second copy gives way to the first.
  $second = Start-Process $exe -PassThru
  if (-not $second.WaitForExit(10000)) { throw 'Two copies are running' }

  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(15000)) { throw 'It did not close' }
  Start-Sleep 3
}

Install
Open 1
Open 2
Install
Open 3
Get-Content $log

# Inside another program's window, the way Majarra shows it: no icon of its own,
# it fills its place, hears the mouse and the keyboard, and goes with its host.
$p = Start-Process $setup '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/inside=1' -PassThru -Wait
if ($p.ExitCode) { throw "Setup ended with $($p.ExitCode)" }
$icons = 'Desktop', 'Programs' | ForEach-Object { Get-ChildItem ([Environment]::GetFolderPath($_)) -Filter *.lnk } | Where-Object { (New-Object -ComObject WScript.Shell).CreateShortcut($_.FullName).TargetPath -eq $exe }
if ($icons) { throw "It still has icons: $icons" }

function Snap([string]$name) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $shot = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  [System.Drawing.Graphics]::FromImage($shot).CopyFromScreen(0, 0, 0, 0, $shot.Size)
  $shot.Save("$PWD\build\seen\$name.png")
}
$number = "$env:TEMP\host"
Remove-Item "$number*" -ErrorAction SilentlyContinue
$theHost = Start-Process pwsh '-NoProfile', '-File', "$PSScriptRoot\host.ps1", $number -PassThru
foreach ($i in 1..30) { Start-Sleep 1; if (Test-Path $number) { break } }
$p = Start-Process $exe "--inside=$(Get-Content $number)" -PassThru
foreach ($i in 1..60) { Start-Sleep 1; if (Test-Path "$number.in") { break } }
if (-not (Test-Path "$number.in")) { Snap 'inside-failed'; throw 'It did not move in' }
Start-Sleep 4
$p.Refresh()
if ($p.HasExited) { throw 'It closed inside its host' }
if ($p.MainWindowHandle -ne 0) { throw 'It still has a window of its own' }
Snap 'inside'
[System.Windows.Forms.SendKeys]::SendWait('{TAB}{TAB}')
Start-Sleep 1
Snap 'inside-keys'

$second = Start-Process $exe -PassThru
if (-not $second.WaitForExit(10000)) { throw 'Two copies are running' }

# Closed any way at all, even by force.
Stop-Process $theHost
if (-not $p.WaitForExit(15000)) { throw 'It stayed after its host' }

# Nobody but us sees this machine's screen: small, for the log.
$big = [System.Drawing.Image]::FromFile("$PWD\build\seen\3.png")
$small = New-Object System.Drawing.Bitmap $big, 800, ([int](800 * $big.Height / $big.Width))
$small.Save("$PWD\build\seen\small.jpg", [System.Drawing.Imaging.ImageFormat]::Jpeg)
Write-Host "SCREEN $([Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\build\seen\small.jpg")))"
Write-Host 'Installed, opened, closed and updated.'
