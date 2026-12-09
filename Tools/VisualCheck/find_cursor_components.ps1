param([Parameter(Mandatory=$true)][string]$Path, [int]$MinR=240, [int]$MinG=205, [int]$MaxB=100, [int]$MinSize=8, [int]$MaxSize=500)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap $Path
$w = $bmp.Width; $h = $bmp.Height
$mask = New-Object 'bool[]' ($w*$h)
for ($y=0; $y -lt $h; $y++) {
  for ($x=0; $x -lt $w; $x++) {
    $c = $bmp.GetPixel($x,$y)
    if ($c.R -ge $MinR -and $c.G -ge $MinG -and $c.B -le $MaxB) { $mask[$y*$w+$x] = $true }
  }
}
$seen = New-Object 'bool[]' ($w*$h)
$components = New-Object System.Collections.Generic.List[object]
for ($y=0; $y -lt $h; $y++) {
  for ($x=0; $x -lt $w; $x++) {
    $idx = $y*$w+$x
    if (-not $mask[$idx] -or $seen[$idx]) { continue }
    $queue = New-Object System.Collections.Generic.Queue[int]
    $queue.Enqueue($idx); $seen[$idx] = $true
    $count=0; $minX=$x; $maxX=$x; $minY=$y; $maxY=$y
    while ($queue.Count -gt 0) {
      $i = $queue.Dequeue(); $count++
      $px = $i % $w; $py = [int][Math]::Floor($i/$w)
      if ($px -lt $minX){$minX=$px}; if($px -gt $maxX){$maxX=$px}
      if ($py -lt $minY){$minY=$py}; if($py -gt $maxY){$maxY=$py}
      foreach($o in @(-1,1,-$w,$w)){
        $ni=$i+$o
        if($ni -lt 0 -or $ni -ge $mask.Length){continue}
        if($o -eq -1 -and $px -eq 0){continue}
        if($o -eq 1 -and $px -eq $w-1){continue}
        if($mask[$ni] -and -not $seen[$ni]){$seen[$ni]=$true; $queue.Enqueue($ni)}
      }
    }
    if($count -ge $MinSize -and $count -le $MaxSize){
      $components.Add([pscustomobject]@{Size=$count;Bbox="$minX,$minY-$maxX,$maxY";Center="$([int](($minX+$maxX)/2)),$([int](($minY+$maxY)/2))"})
    }
  }
}
$components | Sort-Object Size -Descending | Select-Object -First 30 | ForEach-Object { "component size=$($_.Size) bbox=$($_.Bbox) center=$($_.Center)" }
$bmp.Dispose()

