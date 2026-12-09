param(
    [int]$X = 100,
    [int]$Y = 100,
    [int]$Width = 992,
    [int]$Height = 632
)
$ErrorAction = 'Stop'
# SetWindowPos coordinates must be physical pixels, matching UIAutomation.
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class VCW_DpiAwareness {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
public static class VCW_Win32 {
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out VCW_Rect rect);
}
public struct VCW_Rect { public int Left; public int Top; public int Right; public int Bottom; }
"@
[void][VCW_DpiAwareness]::SetProcessDpiAwarenessContext([IntPtr](-4))
[void][VCW_DpiAwareness]::SetProcessDpiAware()
$p = Get-Process Vita3K -ErrorAction Stop | Select-Object -First 1
[void][VCW_Win32]::SetWindowPos($p.MainWindowHandle, [IntPtr]::Zero, $X, $Y, $Width, $Height, 0x0004)
Start-Sleep -Milliseconds 500
$r = New-Object VCW_Rect
[void][VCW_Win32]::GetWindowRect($p.MainWindowHandle, [ref]$r)
"window=$($r.Left),$($r.Top),$($r.Right - $r.Left)x$($r.Bottom - $r.Top)"

