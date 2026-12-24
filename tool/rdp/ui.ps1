Add-Type @"
using System; using System.Runtime.InteropServices;
public class UIH {
 [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
 [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
 [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
 [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }
 [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr e);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 public static void Click(int x, int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(120); mouse_event(2,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(4,0,0,0,UIntPtr.Zero); }
 public static void DClick(int x, int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(120); mouse_event(2,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(50); mouse_event(4,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(2,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(50); mouse_event(4,0,0,0,UIntPtr.Zero); }
 public static void RClick(int x, int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(120); mouse_event(8,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(16,0,0,0,UIntPtr.Zero); }
 public static void Key(byte vk){ keybd_event(vk,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk,0,2,UIntPtr.Zero); }
 static INPUT Vk(ushort vk, bool up){ INPUT i = new INPUT(); i.type=1; i.u.ki.wVk=vk; i.u.ki.wScan=0; i.u.ki.dwFlags = (uint)(up?2:0); return i; }
 static INPUT Uc(ushort ch, bool up){ INPUT i = new INPUT(); i.type=1; i.u.ki.wVk=0; i.u.ki.wScan=ch; i.u.ki.dwFlags = (uint)(4|(up?2:0)); return i; }
 public static void KeyDown(ushort vk){ INPUT[] a = { Vk(vk,false) }; SendInput(1, a, Marshal.SizeOf(typeof(INPUT))); }
 public static void KeyUp(ushort vk){ INPUT[] a = { Vk(vk,true) }; SendInput(1, a, Marshal.SizeOf(typeof(INPUT))); }
 public static void Combo(ushort[] vks){ INPUT[] a = new INPUT[vks.Length*2]; for(int i=0;i<vks.Length;i++){ a[i]=Vk(vks[i],false); a[vks.Length*2-1-i]=Vk(vks[i],true); } SendInput((uint)a.Length, a, Marshal.SizeOf(typeof(INPUT))); }
 public static void Type(string s){ foreach(char c in s){ INPUT[] a = { Uc((ushort)c,false), Uc((ushort)c,true) }; SendInput(2, a, Marshal.SizeOf(typeof(INPUT))); System.Threading.Thread.Sleep(12); } }
}
"@
function Click($x,$y,$wait=0.6){ [UIH]::Click([int]$x,[int]$y); Start-Sleep -Milliseconds ([int]($wait*1000)) }
function DClick($x,$y,$wait=0.8){ [UIH]::DClick([int]$x,[int]$y); Start-Sleep -Milliseconds ([int]($wait*1000)) }
function RClick($x,$y,$wait=0.8){ [UIH]::RClick([int]$x,[int]$y); Start-Sleep -Milliseconds ([int]($wait*1000)) }
function KeyTap($vk,$wait=0.4){ [UIH]::Key([byte]$vk); Start-Sleep -Milliseconds ([int]($wait*1000)) }
function Combo($vks,$wait=0.4){ [UIH]::Combo([uint16[]]$vks); Start-Sleep -Milliseconds ([int]($wait*1000)) }
function T($text,$wait=0.3){ [UIH]::Type([string]$text); Start-Sleep -Milliseconds ([int]($wait*1000)) }
function ClickImage($r,$x,$y,$wait=0.6){ $sx=[int]$r[0]; $sy=[int]$r[1]; Click ($sx+$x) ($sy+$y) $wait }
function Sleep($ms){ Start-Sleep -Milliseconds $ms }
function Fg(){ [UIH]::GetForegroundWindow() }
