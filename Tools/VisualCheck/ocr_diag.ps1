param(
    [Parameter(Mandatory=$true)][string]$Path,
    [int]$Width = 900,
    [int]$Height = 260,
    [int]$Scale = 3
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Image]::FromFile($Path)
$w = [Math]::Min($Width, $src.Width)
$h = [Math]::Min($Height, $src.Height)
$crop = New-Object System.Drawing.Bitmap $w, $h
$g = [System.Drawing.Graphics]::FromImage($crop)
$g.DrawImage($src, (New-Object System.Drawing.Rectangle 0,0,$w,$h), (New-Object System.Drawing.Rectangle 0,0,$w,$h), [System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
$src.Dispose()
$temp = Join-Path ([IO.Path]::GetTempPath()) ('trp_diag_crop_' + [guid]::NewGuid().ToString('N') + '.png')
$crop.Save($temp, [System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose()
try {
    & (Join-Path $PSScriptRoot 'ocr_boxes.ps1') -Path $temp -Scale $Scale
} finally {
    Remove-Item $temp -Force -ErrorAction SilentlyContinue
}

