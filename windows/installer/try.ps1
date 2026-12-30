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

# Nobody but us sees this machine's screen: small, for the log.
$big = [System.Drawing.Image]::FromFile("$PWD\build\seen\3.png")
$small = New-Object System.Drawing.Bitmap $big, 800, ([int](800 * $big.Height / $big.Width))
$small.Save("$PWD\build\seen\small.jpg", [System.Drawing.Imaging.ImageFormat]::Jpeg)
Write-Host "SCREEN $([Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\build\seen\small.jpg")))"
Write-Host 'Installed, opened, closed and updated.'
