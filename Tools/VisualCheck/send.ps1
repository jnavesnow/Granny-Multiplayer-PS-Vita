param(
    [Parameter(Mandatory=$true)][string]$Sequence,
    [int]$GapMs = 60,
    [switch]$NoFocus
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public struct VCS_KeyInput { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public UIntPtr dwExtraInfo; }
public struct VCS_MouseInput { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public UIntPtr dwExtraInfo; }
public struct VCS_HardwareInput { public uint uMsg; public ushort wParamL; public ushort wParamH; }
[StructLayout(LayoutKind.Explicit)]
public struct VCS_InputUnion {
  [FieldOffset(0)] public VCS_KeyInput ki;
  [FieldOffset(0)] public VCS_MouseInput mi;
  [FieldOffset(0)] public VCS_HardwareInput hi;
}
public struct VCS_Input { public uint type; public VCS_InputUnion U; }
public static class VCS_Win32 {
  [DllImport("user32.dll", SetLastError=true)] public static extern uint SendInput(uint nInputs, VCS_Input[] pInputs, int cbSize);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint uCode, uint uMapType);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int cmd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint flags, UIntPtr extra);
}
"@

function Get-Vk([string]$key) {
  switch ($key.Trim().ToUpperInvariant()) {
    'X'{return 0x58}; 'C'{return 0x43}; 'Z'{return 0x5A}; 'V'{return 0x56}
    'Q'{return 0x51}; 'E'{return 0x45}; 'U'{return 0x55}; 'O'{return 0x4F}
    'W'{return 0x57}; 'A'{return 0x41}; 'S'{return 0x53}; 'D'{return 0x44}
    'I'{return 0x49}; 'J'{return 0x4A}; 'K'{return 0x4B}; 'L'{return 0x4C}
    'F'{return 0x46}; 'H'{return 0x48}; 'P'{return 0x50}; 'T'{return 0x54}
    'M'{return 0x4D}; 'ESC'{return 0x1B}; 'ESCAPE'{return 0x1B}
    'ENTER'{return 0x0D}; 'RSHIFT'{return 0xA1}; 'F11'{return 0x7A}
    '{LEFT}'{return 0x25}; '{RIGHT}'{return 0x27}; '{UP}'{return 0x26}; '{DOWN}'{return 0x28}
    default{throw "Unsupported key $key"}
  }
}
function New-KeyInput([uint16]$vk, [bool]$up) {
  $scan = [uint16][VCS_Win32]::MapVirtualKey([uint32]$vk, 0)
  $flags = if ($up) { 0x0002 -bor 0x0008 } else { 0x0008 }
  $ki = New-Object VCS_KeyInput
  $ki.wVk = 0
  $ki.wScan = $scan
  $ki.dwFlags = [uint32]$flags
  $ki.time = 0
  $ki.dwExtraInfo = [UIntPtr]::Zero
  $u = New-Object VCS_InputUnion
  $u.ki = $ki
  $input = New-Object VCS_Input
  $input.type = 1
  $input.U = $u
  return $input
}
function Send-Single([uint16]$vk, [bool]$up) {
  $inputs = New-Object 'VCS_Input[]' 1
  $inputs[0] = New-KeyInput $vk $up
  $size = [Runtime.InteropServices.Marshal]::SizeOf([type]'VCS_Input')
  for ($try = 0; $try -lt 6; $try++) {
    $sent = [VCS_Win32]::SendInput(1, $inputs, $size)
    if ($sent -eq 1) { return }
    Start-Sleep -Milliseconds 40
  }
  # Some foreground-lock states reject SendInput but still accept keybd_event.
  $flags = if ($up) { 0x0002 -bor 0x0008 } else { 0x0008 }
  [VCS_Win32]::keybd_event([byte]$vk, 0, [uint32]$flags, [UIntPtr]::Zero)
}

if (-not $NoFocus) {
  & (Join-Path $PSScriptRoot 'focus.ps1') -CloseDialogs | Out-Null
}
$p = Get-Process Vita3K -ErrorAction Stop | Select-Object -First 1
$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
$game = $null
foreach ($w in $wins) { if ($w.Current.Name -like '*GRMP00001*' -or $w.Current.Name -like '*New Unity Project*') { $game = $w; break } }
if ($null -eq $game) { foreach ($w in $wins) { if ($w.Current.Name) { $game = $w; break } } }
if ($null -eq $game) { throw 'Vita3K game window not found' }
$h = [IntPtr]$game.Current.NativeWindowHandle
[VCS_Win32]::ShowWindow($h, 9) | Out-Null
try { $game.SetFocus() } catch { }
$unusedPid = [uint32]0
$targetTid = [VCS_Win32]::GetWindowThreadProcessId($h, [ref]$unusedPid)
$currentTid = [VCS_Win32]::GetCurrentThreadId()
[VCS_Win32]::AttachThreadInput($currentTid, $targetTid, $true) | Out-Null
[VCS_Win32]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
$fgSet = [VCS_Win32]::SetForegroundWindow($h)
[VCS_Win32]::BringWindowToTop($h) | Out-Null
[VCS_Win32]::SetFocus($h) | Out-Null
[VCS_Win32]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
[VCS_Win32]::AttachThreadInput($currentTid, $targetTid, $false) | Out-Null
Start-Sleep -Milliseconds 200
$fg = [VCS_Win32]::GetForegroundWindow()
"window=$h setForeground=$fgSet foregroundMatch=$($fg -eq $h)"

$log = @()
foreach ($part in ($Sequence -split ';')) {
    $t = $part.Trim()
    if ($t.Length -eq 0) { continue }
    $pieces = $t -split '[:=]'
    if ($pieces.Count -ne 2) { throw "Bad sequence part: $t" }
    $vk = [uint16](Get-Vk $pieces[0])
    $ms = [int]$pieces[1]
    Send-Single $vk $false
    Start-Sleep -Milliseconds $ms
    Send-Single $vk $true
    $log += "$($pieces[0])=$ms"
    if ($GapMs -gt 0) { Start-Sleep -Milliseconds $GapMs }
}
"sequence=$($log -join ',')"

