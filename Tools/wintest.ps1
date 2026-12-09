param(
    [Parameter(Mandatory=$true)][int]$ProcessId,
    [string]$Capture,
    [int]$ClickX = -1,
    [int]$ClickY = -1,
    [string]$Key
)
# Capture or click inside a PC test window (client coordinates, 960x544 window).
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public struct WT_RECT { public int Left; public int Top; public int Right; public int Bottom; }
public struct WT_POINT { public int X; public int Y; }
public static class WT {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out WT_RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref WT_POINT p);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
}
"@
[WT]::SetProcessDPIAware() | Out-Null
$p = Get-Process -Id $ProcessId
$h = $p.MainWindowHandle
[WT]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 200
$r = New-Object WT_RECT
[WT]::GetClientRect($h, [ref]$r) | Out-Null
$o = New-Object WT_POINT
[WT]::ClientToScreen($h, [ref]$o) | Out-Null
if ($ClickX -ge 0) {
    [WT]::SetCursorPos($o.X + $ClickX, $o.Y + $ClickY) | Out-Null
    Start-Sleep -Milliseconds 100
    [WT]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [WT]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    "clicked $ClickX,$ClickY"
}
if ($Key) {
    $vk = [byte]([int]$Key)
    [WT]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120; [WT]::keybd_event($vk, 0, 2, [UIntPtr]::Zero)
    "key $Key"
}
if ($Capture) {
    Start-Sleep -Milliseconds 300
    $bmp = New-Object System.Drawing.Bitmap ($r.Right), ($r.Bottom)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($o.X, $o.Y, 0, 0, $bmp.Size)
    $bmp.Save($Capture, [System.Drawing.Imaging.ImageFormat]::Png)
    "saved $Capture ($($r.Right)x$($r.Bottom))"
}
