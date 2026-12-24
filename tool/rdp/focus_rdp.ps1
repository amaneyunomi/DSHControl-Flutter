Add-Type @"
using System; using System.Runtime.InteropServices;
public class FgRdp {
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
 [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern bool SetFocus(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, System.Text.StringBuilder sb, int n);
}
"@
function Get-RdpHwnd {
  $p = Get-Process mstsc -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if ($p) { return [IntPtr]$p.MainWindowHandle }
  return [IntPtr]::Zero
}
$script:RDP_HWND = Get-RdpHwnd
function FocusRdp {
  $h = Get-RdpHwnd
  if ($h -eq [IntPtr]::Zero) { return $false }
  $script:RDP_HWND = $h
  for ($i=0; $i -lt 8; $i++) {
    $fg=[FgRdp]::GetForegroundWindow()
    if ($fg -eq $h) { return $true }
    $p=[uint32]0; $ft=[FgRdp]::GetWindowThreadProcessId($fg,[ref]$p); $ct=[FgRdp]::GetCurrentThreadId()
    [FgRdp]::AttachThreadInput($ct,$ft,$true) | Out-Null
    [FgRdp]::ShowWindow($h,9) | Out-Null
    [FgRdp]::BringWindowToTop($h) | Out-Null
    [FgRdp]::SetForegroundWindow($h) | Out-Null
    [FgRdp]::SetFocus($h) | Out-Null
    [FgRdp]::AttachThreadInput($ct,$ft,$false) | Out-Null
    Start-Sleep -Milliseconds 250
    if ([FgRdp]::GetForegroundWindow() -eq $h) { return $true }
  }
  return $false
}
