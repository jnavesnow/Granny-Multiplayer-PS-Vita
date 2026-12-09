param(
    [Parameter(Mandatory=$true)][string]$Key,
    [Parameter(Mandatory=$true)][string]$OutputDir,
    [string]$Name = 'held',
    [int]$HoldMs = 5000,
    [int]$CaptureAtMs = 1200
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public struct HCAP_KeyInput { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public UIntPtr dwExtraInfo; }
[StructLayout(LayoutKind.Explicit)]
public struct HCAP_InputUnion { [FieldOffset(0)] public HCAP_KeyInput ki; }
public struct HCAP_Input { public uint type; public HCAP_InputUnion U; }
public static class HCAP_Win32 {
  [DllImport("user32.dll", SetLastError=true)] public static extern uint SendInput(uint nInputs, HCAP_Input[] pInputs, int cbSize);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint uCode, uint uMapType);
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int cmd);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
}
"@

function Send-Key([uint16]$vk, [bool]$up) {
  $ki = New-Object HCAP_KeyInput
  $ki.wVk = 0
  $ki.wScan = [uint16][HCAP_Win32]::MapVirtualKey([uint32]$vk, 0)
  $ki.dwFlags = if ($up) { [uint32](0x0002 -bor 0x0008) } else { [uint32]0x0008 }
  $ki.time = 0
  $ki.dwExtraInfo = [UIntPtr]::Zero
  $u = New-Object HCAP_InputUnion
  $u.ki = $ki
  $input = New-Object HCAP_Input
  $input.type = 1
  $input.U = $u
  $inputs = New-Object 'HCAP_Input[]' 1
  $inputs[0] = $input
  $size = [Runtime.InteropServices.Marshal]::SizeOf([type]'HCAP_Input')
  for ($try = 0; $try -lt 6; $try++) {
    $sent = [HCAP_Win32]::SendInput(1, $inputs, $size)
    if ($sent -eq 1) { return }
    Start-Sleep -Milliseconds 40
  }
  throw "SendInput sent $sent of 1 after 6 tries"
}

function Get-Vk([string]$k) {
  switch ($k.Trim().ToUpperInvariant()) {
    'X'{return 0x58}; 'C'{return 0x43}; 'Z'{return 0x5A}; 'V'{return 0x56}
    'Q'{return 0x51}; 'E'{return 0x45}; 'U'{return 0x55}; 'O'{return 0x4F}
    'W'{return 0x57}; 'A'{return 0x41}; 'S'{return 0x53}; 'D'{return 0x44}
    'I'{return 0x49}; 'J'{return 0x4A}; 'K'{return 0x4B}; 'L'{return 0x4C}
    'F'{return 0x46}; 'H'{return 0x48}; 'P'{return 0x50}; 'M'{return 0x4D}
    'ESC'{return 0x1B}; 'ESCAPE'{return 0x1B}; 'ENTER'{return 0x0D}; 'RSHIFT'{return 0xA1}
    '{LEFT}'{return 0x25}; '{RIGHT}'{return 0x27}; '{UP}'{return 0x26}; '{DOWN}'{return 0x28}
    default{throw "Unsupported key $k"}
  }
}

& (Join-Path $PSScriptRoot 'focus.ps1') -CloseDialogs | Out-Null
$p = Get-Process Vita3K -ErrorAction Stop | Select-Object -First 1
$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
$game = $null
foreach ($w in $wins) {
  if (($w.Current.Name -like '*GRMP00001*' -or $w.Current.Name -like '*New Unity Project*') -and $w.Current.ClassName -notlike '*Dialog*') { $game = $w; break }
}
if ($null -eq $game) { throw 'Vita3K game window not found' }
$h = [IntPtr]$game.Current.NativeWindowHandle
[void][HCAP_Win32]::ShowWindow($h, 9)
$unusedPid = [uint32]0
$targetTid = [HCAP_Win32]::GetWindowThreadProcessId($h, [ref]$unusedPid)
$currentTid = [HCAP_Win32]::GetCurrentThreadId()
[void][HCAP_Win32]::AttachThreadInput($currentTid, $targetTid, $true)
[HCAP_Win32]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
$fgSet = [HCAP_Win32]::SetForegroundWindow($h)
[void][HCAP_Win32]::BringWindowToTop($h)
[void][HCAP_Win32]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
[void][HCAP_Win32]::AttachThreadInput($currentTid, $targetTid, $false)
Start-Sleep -Milliseconds 200
$fg = [HCAP_Win32]::GetForegroundWindow()
"window=$h setForeground=$fgSet foregroundMatch=$($fg -eq $h)"

$vk = [uint16](Get-Vk $Key)
Send-Key $vk $false
try {
  $delay = [Math]::Min($CaptureAtMs, $HoldMs)
  Start-Sleep -Milliseconds $delay
  & (Join-Path $PSScriptRoot 'capture.ps1') -OutputDir $OutputDir -Name $Name -NoFocus | ForEach-Object { $_ }
  $remaining = $HoldMs - $delay
  if ($remaining -gt 0) { Start-Sleep -Milliseconds $remaining }
}
finally {
  Send-Key $vk $true
}
"held_key=$Key hold=$HoldMs capture_at=$CaptureAtMs"

