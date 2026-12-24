Add-Type @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public class WR {
 [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
 [DllImport("user32.dll")] public static extern bool EnumWindows(WRcb cb, IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int n);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
 public delegate bool WRcb(IntPtr h, IntPtr l);
}
"@
$mstscPids = @(Get-Process mstsc -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
"mstsc pids: $($mstscPids -join ',')"
$fg=[WR]::GetForegroundWindow()
$sb=New-Object System.Text.StringBuilder 256; [void][WR]::GetWindowText($fg,$sb,256)
"foreground: $fg [$($sb.ToString())]"
$rows=New-Object System.Collections.Generic.List[object]
$cb={ param($h,$l)
  $procId=[uint32]0; [void][WR]::GetWindowThreadProcessId($h,[ref]$procId)
  if ($mstscPids -notcontains [int]$procId) { return $true }
  $t=New-Object System.Text.StringBuilder 512; [void][WR]::GetWindowText($h,$t,512)
  $c=New-Object System.Text.StringBuilder 256; [void][WR]::GetClassName($h,$c,256)
  $r=New-Object WR+RECT; [void][WR]::GetWindowRect($h,[ref]$r)
  $rows.Add([pscustomobject]@{Hwnd=$h;Pid=$procId;Vis=[WR]::IsWindowVisible($h);Iconic=[WR]::IsIconic($h);Class=$c.ToString();Title=$t.ToString();Rect="$($r.L),$($r.T),$($r.R),$($r.B)"})
  return $true }
[void][WR]::EnumWindows($cb,[IntPtr]::Zero)
$rows | Format-Table -AutoSize | Out-String -Width 400
