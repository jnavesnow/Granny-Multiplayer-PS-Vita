param(
    [Parameter(Mandatory=$true)][string]$PathA,
    [Parameter(Mandatory=$true)][string]$PathB,
    [int]$OffsetX = 180,
    [int]$OffsetY = 180,
    [int]$Width = 600,
    [int]$Height = 320,
    [int]$Threshold = 24,
    [int]$MinRegion = 200
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bitmapA = [System.Drawing.Bitmap]::FromFile($PathA)
$bitmapB = [System.Drawing.Bitmap]::FromFile($PathB)
$minWidth = [Math]::Min([int]($bitmapA.Width), [int]($bitmapB.Width))
$minHeight = [Math]::Min([int]($bitmapA.Height), [int]($bitmapB.Height))
$cropWidth = [Math]::Min([int]$Width, $minWidth - [int]$OffsetX)
$cropHeight = [Math]::Min([int]$Height, $minHeight - [int]$OffsetY)
if ($cropWidth -le 0 -or $cropHeight -le 0) { throw "Invalid crop region: images=${minWidth}x${minHeight} crop=$OffsetX,$OffsetY,${Width}x${Height}" }
$changed = 0
$total = $cropWidth * $cropHeight
for ($row = 0; $row -lt $cropHeight; $row++) {
    for ($col = 0; $col -lt $cropWidth; $col++) {
        $ca = $bitmapA.GetPixel($col + $OffsetX, $row + $OffsetY)
        $cb = $bitmapB.GetPixel($col + $OffsetX, $row + $OffsetY)
        $d = [Math]::Abs([int]$ca.R - [int]$cb.R) + [Math]::Abs([int]$ca.G - [int]$cb.G) + [Math]::Abs([int]$ca.B - [int]$cb.B)
        if ($d -gt $Threshold) { $changed++ }
    }
}
"world_crop=$OffsetX,$OffsetY,${cropWidth}x${cropHeight}"
"world_changed=$changed pct=$([Math]::Round(100.0 * $changed / $total, 3))%"
$bitmapA.Dispose()
$bitmapB.Dispose()

