param(
    [Parameter(Mandatory=$true)][int]$X,
    [Parameter(Mandatory=$true)][int]$Y,
    [int]$DelayMs = 80,
    [switch]$MoveOnly,
    [switch]$NoFocus
)
$ErrorAction='Stop'
# The harness works in physical pixels from UIAutomation/GetWindowRect. On a
# scaled desktop a DPI-unaware PowerShell silently rescales SetCursorPos again,
# which clamps lower game/menu clicks. Opt this process into per-monitor DPI
# awareness before any coordinate APIs are used.
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class VCC_DpiAwareness {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
"@
[void][VCC_DpiAwareness]::SetProcessDpiAwarenessContext([IntPtr](-4))
[void][VCC_DpiAwareness]::SetProcessDpiAware()
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public struct VCC_Rect { public int Left; public int Top; public int Right; public int Bottom; }
public static class VCC_Win32 {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out VCC_Rect rect);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int cmd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
}
"@

function Get-Scale([int]$Width, [int]$Height) {
    if ($Width -lt 960 -or $Height -lt 544) { return 1.0 }
    $candidate = [Math]::Min(($Width - 32) / 960.0, ($Height - 88) / 544.0)
    if ($candidate -lt 1.0) { $candidate = 1.0 }
    return [Math]::Floor($candidate * 4.0) / 4.0
}

if (-not $NoFocus) {
    & (Join-Path $PSScriptRoot 'focus.ps1') -CloseDialogs | Out-Null
}
$p = Get-Process Vita3K -ErrorAction Stop | Select-Object -First 1
$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
$game = $null
foreach ($w in $wins) { if ($w.Current.Name -like '*GRMP00001*' -and $w.Current.ClassName -notlike '*Dialog*') { $game = $w; break } }
if ($null -eq $game) { throw 'Vita3K game window not found' }

$h = [IntPtr]$game.Current.NativeWindowHandle
[void][VCC_Win32]::ShowWindow($h, 9)
try { $game.SetFocus() } catch { }
$unusedPid = [uint32]0
$targetTid = [VCC_Win32]::GetWindowThreadProcessId($h, [ref]$unusedPid)
$currentTid = [VCC_Win32]::GetCurrentThreadId()
[VCC_Win32]::AttachThreadInput($currentTid, $targetTid, $true) | Out-Null
[VCC_Win32]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
$fgSet = [VCC_Win32]::SetForegroundWindow($h)
[VCC_Win32]::BringWindowToTop($h) | Out-Null
[VCC_Win32]::SetFocus($h) | Out-Null
[VCC_Win32]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
[VCC_Win32]::AttachThreadInput($currentTid, $targetTid, $false) | Out-Null
Start-Sleep -Milliseconds 200

$wr = New-Object VCC_Rect
[VCC_Win32]::GetWindowRect($h, [ref]$wr) | Out-Null
$imgW = $wr.Right - $wr.Left
$imgH = $wr.Bottom - $wr.Top
$scale = Get-Scale $imgW $imgH
$absX = [int][Math]::Round($wr.Left + 16 + ($X * $scale))
$absY = [int][Math]::Round($wr.Top + 72 + ($Y * $scale))
[VCC_Win32]::SetCursorPos($absX, $absY) | Out-Null
Start-Sleep -Milliseconds 80
if (-not $MoveOnly) {
    [VCC_Win32]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds $DelayMs
    [VCC_Win32]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
}
$fg = [VCC_Win32]::GetForegroundWindow()
"window=$($wr.Left),$($wr.Top),${imgW}x${imgH} scale=$scale game_click=$X,$Y absolute=$absX,$absY moveOnly=$MoveOnly setForeground=$fgSet foregroundMatch=$($fg -eq $h)"

