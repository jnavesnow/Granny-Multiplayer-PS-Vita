param([Parameter(Mandatory=$true)][string]$Path, [int]$MinR=215, [int]$MinG=180, [int]$MaxB=130)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap $Path
$w = $bmp.Width
$h = $bmp.Height
$pts = New-Object System.Collections.Generic.List[object]
for ($y=0; $y -lt $h; $y++) {
    for ($x=0; $x -lt $w; $x++) {
        $c = $bmp.GetPixel($x,$y)
        if ($c.R -ge $MinR -and $c.G -ge $MinG -and $c.B -le $MaxB) {
            $pts.Add([pscustomobject]@{X=$x;Y=$y})
        }
    }
}
if ($pts.Count -eq 0) { "cursor_pixels=0"; exit }
$xs = @($pts | ForEach-Object { $_.X })
$ys = @($pts | ForEach-Object { $_.Y })
$cx = [Math]::Round((($xs | Measure-Object -Average).Average),1)
$cy = [Math]::Round((($ys | Measure-Object -Average).Average),1)
"cursor_pixels=$($pts.Count) bbox=$((($xs|Measure-Object -Minimum).Minimum)),$((($ys|Measure-Object -Minimum).Minimum))-$((($xs|Measure-Object -Maximum).Maximum)),$((($ys|Measure-Object -Maximum).Maximum)) centroid=$cx,$cy"
$bmp.Dispose()

