# A window of another program, for try.ps1: what Majarra is to Zabonak. Writes
# its number, puts whatever moves in under its own strip, and goes when closed.
param([string]$number)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace W -Name Api -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowExW(IntPtr p, IntPtr a, string c, IntPtr t);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr GetPropW(IntPtr w, string n);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr w, IntPtr a, int x, int y, int cx, int cy, uint f);
[DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr w);
'@
[W.Api]::SetProcessDpiAwarenessContext(-4) | Out-Null
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Host'; $form.StartPosition = 'Manual'; $form.Left = 0; $form.Top = 0; $form.Width = 1024; $form.Height = 720; $form.BackColor = 'Khaki'; $form.TopMost = $true
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 200
$timer.Add_Tick({
  $w = [W.Api]::FindWindowExW($form.Handle, 0, 'ZABONAK_WINDOW', 0)
  if ($w -eq 0 -or [W.Api]::GetPropW($w, 'ZabonakReady') -eq 0) { return }
  $timer.Stop()
  [W.Api]::SetWindowPos($w, 0, 0, 60, $form.ClientSize.Width, $form.ClientSize.Height - 60, 0) | Out-Null
  [W.Api]::SetFocus($w) | Out-Null
  'in' | Set-Content "$number.in"
})
$form.Add_Shown({ $form.Handle.ToInt64() | Set-Content $number; $timer.Start() })
[System.Windows.Forms.Application]::Run($form)
