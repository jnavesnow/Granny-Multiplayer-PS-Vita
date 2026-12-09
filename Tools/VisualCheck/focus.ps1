param([switch]$CloseDialogs)
$ErrorActionPreference = 'Stop'
# Keep cursor coordinates in the same physical pixel space as UIAutomation.
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class VCF_DpiAwareness {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
"@
[void][VCF_DpiAwareness]::SetProcessDpiAwarenessContext([IntPtr](-4))
[void][VCF_DpiAwareness]::SetProcessDpiAware()
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public struct VCF_Rect { public int Left; public int Top; public int Right; public int Bottom; }
public static class VCF_Win32 {
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int cmd);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out VCF_Rect rect);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int maxCount);
}
"@

$p = Get-Process Vita3K -ErrorAction Stop | Select-Object -First 1
$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)

if ($CloseDialogs) {
    foreach ($w in $wins) {
        $name = $w.Current.Name
        $class = $w.Current.ClassName
        if ($name -eq 'Controls' -or $class -eq 'ControlsDialog') {
            $hDialog = [IntPtr]$w.Current.NativeWindowHandle
            [void][VCF_Win32]::PostMessage($hDialog, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 500
            "closed_dialog=$name"
        }
    }
    $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
}

$game = $null
foreach ($w in $wins) {
    if ($w.Current.Name -like '*GRMP00001*' -and $w.Current.ClassName -notlike '*Dialog*') { $game = $w; break }
}
if ($null -eq $game) { throw 'Vita3K game window not found' }
$h = [IntPtr]$game.Current.NativeWindowHandle
[void][VCF_Win32]::ShowWindow($h, 9)

function Set-GameForeground {
    $unusedPid = [uint32]0
    $targetTid = [VCF_Win32]::GetWindowThreadProcessId($h, [ref]$unusedPid)
    $currentTid = [VCF_Win32]::GetCurrentThreadId()
    [VCF_Win32]::AttachThreadInput($currentTid, $targetTid, $true) | Out-Null
    [VCF_Win32]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
    $ok = [VCF_Win32]::SetForegroundWindow($h)
    [VCF_Win32]::BringWindowToTop($h) | Out-Null
    [VCF_Win32]::SetFocus($h) | Out-Null
    [VCF_Win32]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    [VCF_Win32]::AttachThreadInput($currentTid, $targetTid, $false) | Out-Null
    return $ok
}

$fgSet = Set-GameForeground
Start-Sleep -Milliseconds 150
$fg = [VCF_Win32]::GetForegroundWindow()

# Windows can leave GetForegroundWindow() == 0 after modal dialogs close. A real
# mouse click on the game title bar restores the input desktop and unblocks SendInput.
if ($fg -eq [IntPtr]::Zero -or $fg -ne $h) {
    $wr = New-Object VCF_Rect
    [void][VCF_Win32]::GetWindowRect($h, [ref]$wr)
    $clickX = [int](($wr.Left + $wr.Right) / 2)
    $clickY = [int]($wr.Top + 30)
    [VCF_Win32]::SetCursorPos($clickX, $clickY) | Out-Null
    Start-Sleep -Milliseconds 120
    [VCF_Win32]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [VCF_Win32]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 300
    $fgSet = Set-GameForeground
    Start-Sleep -Milliseconds 150
    $fg = [VCF_Win32]::GetForegroundWindow()
    "titlebar_click=$clickX,$clickY"
}

$sb = New-Object System.Text.StringBuilder 512
[void][VCF_Win32]::GetWindowText($fg, $sb, $sb.Capacity)
"window=$h setForeground=$fgSet foregroundMatch=$($fg -eq $h) foregroundTitle=$($sb.ToString())"

