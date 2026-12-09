param(
    [Parameter(Mandatory=$true)][string]$Path,
    [int]$X = 0,
    [int]$Y = 0,
    [int]$Width = 900,
    [int]$Height = 260,
    [int]$Scale = 4
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Bitmap]::FromFile($Path)
$w = [Math]::Min($Width, [int]($src.Width) - $X)
$h = [Math]::Min($Height, [int]($src.Height) - $Y)
if ($w -le 0 -or $h -le 0) { throw "Invalid region $X,$Y,${Width}x${Height}" }
$crop = New-Object System.Drawing.Bitmap ([int]($w * $Scale)), ([int]($h * $Scale))
$g = [System.Drawing.Graphics]::FromImage($crop)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$g.DrawImage($src, (New-Object System.Drawing.Rectangle 0,0,([int]($w*$Scale)),([int]($h*$Scale))), (New-Object System.Drawing.Rectangle $X,$Y,$w,$h), [System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
$src.Dispose()
$temp = Join-Path ([IO.Path]::GetTempPath()) ('trp_region_' + [guid]::NewGuid().ToString('N') + '.png')
$crop.Save($temp, [System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose()
try {
    & (Join-Path $PSScriptRoot 'ocr_boxes.ps1') -Path $temp -Scale 1 | ForEach-Object { $_ }
} finally {
    Remove-Item $temp -Force -ErrorAction SilentlyContinue
}

