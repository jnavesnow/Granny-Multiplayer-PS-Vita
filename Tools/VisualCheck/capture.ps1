param(
    [Parameter(Mandatory=$true)][string]$OutputDir,
    [string]$Name = 'frame',
    [switch]$NoCrop,
    [switch]$NoFocus
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public struct VC_RECT { public int Left; public int Top; public int Right; public int Bottom; }
public static class VC_Win32 {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out VC_RECT rect);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
}
"@

function Get-GameRect {
    param([int]$Width, [int]$Height)
    if ($Width -lt 960 -or $Height -lt 544) { return @{ X=0; Y=0; W=$Width; H=$Height; Scale=1.0 } }
    $candidate = [Math]::Min(($Width - 32) / 960.0, ($Height - 88) / 544.0)
    if ($candidate -lt 1.0) { $candidate = 1.0 }
    $scale = [Math]::Floor($candidate * 4.0) / 4.0
    $x = 16
    $y = 72
    $w = [int][Math]::Round(960.0 * $scale)
    $h = [int][Math]::Round(544.0 * $scale)
    if ($x + $w -gt $Width) { $x = [Math]::Max(0, $Width - $w) }
    if ($y + $h -gt $Height) { $y = [Math]::Max(0, $Height - $h) }
    return @{ X=$x; Y=$y; W=$w; H=$h; Scale=$scale }
}

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if (-not $NoFocus) {
    & (Join-Path $PSScriptRoot 'focus.ps1') -CloseDialogs | Out-Null
}
$p = Get-Process Vita3K -ErrorAction Stop | Select-Object -First 1
$root = [System.Windows.Automation.AutomationElement]::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
$game = $null
foreach ($w in $wins) {
    if ($w.Current.Name -like '*GRMP00001*' -and $w.Current.ClassName -notlike '*Dialog*') { $game = $w; break }
}
if ($null -eq $game) { throw 'Vita3K game window not found' }
$h = [IntPtr]$game.Current.NativeWindowHandle
$r = New-Object VC_RECT
[void][VC_Win32]::GetWindowRect($h, [ref]$r)
$width = $r.Right - $r.Left
$height = $r.Bottom - $r.Top

$safeName = ($Name -replace '[^A-Za-z0-9_.-]+','_')
$fullPath = Join-Path $OutputDir ($safeName + '.png')
$bmp = New-Object System.Drawing.Bitmap($width, $height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
try {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $hdc = $g.GetHdc()
        try { [void][VC_Win32]::PrintWindow($h, $hdc, 2) }
        finally { $g.ReleaseHdc($hdc) }
    }
    finally { $g.Dispose() }
    $bmp.Save($fullPath, [System.Drawing.Imaging.ImageFormat]::Png)

    if (-not $NoCrop) {
        $gr = Get-GameRect -Width $width -Height $height
        $crop = $bmp.Clone(
            [System.Drawing.Rectangle]::new([int]$gr.X, [int]$gr.Y, [int]$gr.W, [int]$gr.H),
            [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
        )
        try {
            $cropPath = Join-Path $OutputDir ($safeName + '.game.png')
            $crop.Save($cropPath, [System.Drawing.Imaging.ImageFormat]::Png)
            "crop=$cropPath"
        }
        finally { $crop.Dispose() }
    }
}
finally { $bmp.Dispose() }

"full=$fullPath"
"window=$($r.Left),$($r.Top),${width}x${height}"
$grFinal = Get-GameRect -Width $width -Height $height
"game_rect=$($grFinal.X),$($grFinal.Y),$($grFinal.W)x$($grFinal.H) scale=$($grFinal.Scale)"
"title=$($game.Current.Name)"

