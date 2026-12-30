# On the build machine: is what the user downloads a program that opens, shows
# the linking code, and finds its own storage again after closing and updating?
$ErrorActionPreference = 'Stop'
$setup = (Get-ChildItem build\setup\*.exe)[0].FullName
$exe = "$env:LOCALAPPDATA\Programs\Zabonak\Zabonak.exe"
$log = "$env:LOCALAPPDATA\Zabonak\Zabonak\trial.log"
New-Item -ItemType Directory -Force build\seen | Out-Null

function Install {
  $p = Start-Process $setup '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait
  if ($p.ExitCode) { throw "Setup ended with $($p.ExitCode)" }
}

function Open([int]$time) {
  $p = Start-Process $exe -PassThru
  $want = "opened=$time linked=False"
  foreach ($i in 1..90) {
    Start-Sleep 1
    if ($p.HasExited) { throw "It closed by itself: $($p.ExitCode)" }
    if ((Test-Path $log) -and (Select-String -Quiet -SimpleMatch $want $log)) { break }
  }
  Start-Sleep 4
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $shot = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  [System.Drawing.Graphics]::FromImage($shot).CopyFromScreen(0, 0, 0, 0, $shot.Size)
  $shot.Save("$PWD\build\seen\$time.png")
  if (Test-Path $log) { Copy-Item $log build\seen\ ; Get-Content $log }
  if (-not (Test-Path $log) -or -not (Select-String -Quiet -SimpleMatch $want $log)) { throw "Never saw: $want" }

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
Write-Host 'Installed, opened, closed and updated; the storage was there each time.'
