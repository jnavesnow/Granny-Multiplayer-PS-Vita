param([string]$Path='C:\Vita3k\textures\export')
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$files = @(Get-ChildItem $Path -Recurse -File -Force | Where-Object { $_.Extension -in @('.png','.dds') } | Sort-Object Name)
"files=$($files.Count)"
foreach ($f in $files) {
    if ($f.Extension -eq '.dds') { "$($f.Name) dds bytes=$($f.Length)"; continue }
    $img = [System.Drawing.Bitmap]::FromFile($f.FullName)
    try {
        $w = $img.Width; $h = $img.Height
        $step = [Math]::Max(1, [int][Math]::Floor([Math]::Min($w,$h)/16))
        $total=0; $sr=0; $sg=0; $sb=0; $buckets=@{}
        for ($y=0; $y -lt $h; $y += $step) {
            for ($x=0; $x -lt $w; $x += $step) {
                $c = $img.GetPixel($x,$y)
                $total++
                $sr += $c.R; $sg += $c.G; $sb += $c.B
                $qr = [int]([Math]::Floor($c.R/16)*16)
                $qg = [int]([Math]::Floor($c.G/16)*16)
                $qb = [int]([Math]::Floor($c.B/16)*16)
                $key = '{0:X2}{1:X2}{2:X2}' -f $qr,$qg,$qb
                if ($buckets.ContainsKey($key)) { $buckets[$key]++ } else { $buckets[$key]=1 }
            }
        }
        $ar=[int][Math]::Round($sr/$total); $ag=[int][Math]::Round($sg/$total); $ab=[int][Math]::Round($sb/$total)
        $top = $buckets.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 3
        $topText = ($top | ForEach-Object { "$($_.Key)=$([Math]::Round(100*$_.Value/$total,1))%" }) -join ' '
        "$($f.Name) ${w}x${h} bytes=$($f.Length) avg=#{0:X2}{1:X2}{2:X2} top=$topText" -f $ar,$ag,$ab
    } finally { $img.Dispose() }
}

