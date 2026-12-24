Add-Type @"
using System; using System.Runtime.InteropServices;
public class WR {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder sb, int n);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  public static System.Collections.Generic.List<string> List(){
    var res = new System.Collections.Generic.List<string>();
    EnumWindows((h,l)=>{ uint pid; GetWindowThreadProcessId(h, out pid);
      var sb=new System.Text.StringBuilder(256); GetWindowText(h, sb, 256);
      string t=sb.ToString();
      if(pid!=0 && t.Length>0 && IsWindowVisible(h)){ RECT r; GetWindowRect(h, out r); res.Add(pid+"|"+t+"|"+r.L+","+r.T+","+r.R+","+r.B); }
      return true; }, IntPtr.Zero);
    return res; } }
"@
$out = @()
$fg = [WR]::GetForegroundWindow(); $p=[uint32]0; [WR]::GetWindowThreadProcessId($fg,[ref]$p) | Out-Null
$out += "FG pid=$p"
$cp = New-Object WR+POINT; [WR]::GetCursorPos([ref]$cp) | Out-Null; $out += "CURSOR $($cp.X),$($cp.Y)"
Set-Content -Path '\\tsclient\E\project\dsh-control-flutter\build\rdp\winlist.txt' -Value ([WR]::List() -join "`n") -Encoding UTF8
Set-Content -Path '\\tsclient\E\project\dsh-control-flutter\build\rdp\winrect.txt' -Value ($out -join "`n") -Encoding UTF8
