param(
    [Parameter(Mandatory=$true)][string]$Key,
    [int]$HoldMs = 1000
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class SVK_Win32 {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
}
"@
$map = @{
  'X'=0x58; 'C'=0x43; 'V'=0x56; 'W'=0x57; 'A'=0x41; 'S'=0x53; 'D'=0x44
  'RSHIFT'=0xA1; 'ENTER'=0x0D; 'UP'=0x26; 'DOWN'=0x28; 'LEFT'=0x25; 'RIGHT'=0x27
}
$keyUpper = $Key.Trim().ToUpperInvariant()
if (-not $map.ContainsKey($keyUpper)) { throw "Unsupported key $Key" }
& (Join-Path $PSScriptRoot 'focus.ps1') -CloseDialogs | Out-Null
Start-Sleep -Milliseconds 200
$vk = [byte]$map[$keyUpper]
[SVK_Win32]::keybd_event($vk, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds $HoldMs
[SVK_Win32]::keybd_event($vk, 0, 2, [UIntPtr]::Zero)
"vk_key=$keyUp hold=$HoldMs"

