param(
    [string]$Path = 'C:\Users\admin\AppData\Local\Temp\opencode\Vita3K.game.png',
    [int]$TopColors = 8,
    [int]$QuantStep = 8,
    [int]$GridCols = 10,
    [int]$GridRows = 6
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Get-GameRect {
    param([int]$Width, [int]$Height)

    # Cropped game images contain only the scaled 960x544 client.
    $scale = [Math]::Min($Width / 960.0, $Height / 544.0)
    $q = [Math]::Round($scale * 4.0) / 4.0
    if ($q -ge 1.0 -and
        [Math]::Abs(($Width - 960.0 * $q)) -le 4 -and
        [Math]::Abs(($Height - 544.0 * $q)) -le 4) {
        return @{ X = 0; Y = 0; W = $Width; H = $Height }
    }

    # Full Vita3K window: 960x544 client + 16px sides, 72px title, 16px bottom.
    if ($Width -ge 960 -and $Height -ge 544) {
        $candidate = [Math]::Min(($Width - 32) / 960.0, ($Height - 88) / 544.0)
        if ($candidate -lt 1.0) { $candidate = 1.0 }
        $s = [Math]::Floor($candidate * 4.0) / 4.0
        $x = 16
        $y = 72
        $w = [int][Math]::Round(960.0 * $s)
        $h = [int][Math]::Round(544.0 * $s)
        if ($x + $w -gt $Width) { $x = [Math]::Max(0, $Width - $w) }
        if ($y + $h -gt $Height) { $y = [Math]::Max(0, $Height - $h) }
        return @{ X = $x; Y = $y; W = $w; H = $h }
    }

    return @{ X = 0; Y = 0; W = $Width; H = $Height }
}

$img = $null
$crop = $null
try {
    $img = [System.Drawing.Bitmap]::FromFile($Path)
    $rect = Get-GameRect -Width $img.Width -Height $img.Height
    $crop = $img.Clone(
        [System.Drawing.Rectangle]::new($rect.X, $rect.Y, $rect.W, $rect.H),
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )

    $data = $crop.LockBits(
        [System.Drawing.Rectangle]::new(0, 0, $crop.Width, $crop.Height),
        [System.Drawing.Imaging.ImageLockMode]::ReadOnly,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )
    $bytes = New-Object byte[] ($data.Stride * $crop.Height)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $crop.UnlockBits($data)

    $total = [long]($crop.Width * $crop.Height)
    [long]$sumR = 0; [long]$sumG = 0; [long]$sumB = 0; [long]$sumL = 0
    [int]$minR = 255; [int]$minG = 255; [int]$minB = 255
    [int]$maxR = 0; [int]$maxG = 0; [int]$maxB = 0
    [long]$black = 0; [long]$dark = 0; [long]$white = 0
    $hist = @{}
    $qhist = @{}

    for ($y = 0; $y -lt $crop.Height; $y++) {
        $row = $y * $data.Stride
        for ($x = 0; $x -lt $crop.Width; $x++) {
            $i = $row + ($x * 4)
            [int]$b = $bytes[$i]
            [int]$g = $bytes[$i + 1]
            [int]$r = $bytes[$i + 2]

            $sumR += $r; $sumG += $g; $sumB += $b
            $lum = (0.2126 * $r) + (0.7152 * $g) + (0.0722 * $b)
            $sumL += $lum

            if ($r -lt $minR) { $minR = $r }
            if ($g -lt $minG) { $minG = $g }
            if ($b -lt $minB) { $minB = $b }
            if ($r -gt $maxR) { $maxR = $r }
            if ($g -gt $maxG) { $maxG = $g }
            if ($b -gt $maxB) { $maxB = $b }

            if ($r -le 8 -and $g -le 8 -and $b -le 8) { $black++ }
            if ($lum -lt 64) { $dark++ }
            if ($r -ge 224 -and $g -ge 224 -and $b -ge 224) { $white++ }

            [long]$key = ([long]$r -shl 16) -bor ([long]$g -shl 8) -bor [long]$b
            if ($hist.ContainsKey($key)) { $hist[$key] = [long]$hist[$key] + 1 } else { $hist[$key] = 1 }

            [int]$qr = [int][Math]::Floor($r / $QuantStep)
            [int]$qg = [int][Math]::Floor($g / $QuantStep)
            [int]$qb = [int][Math]::Floor($b / $QuantStep)
            [long]$qkey = ([long]$qr -shl 10) -bor ([long]$qg -shl 5) -bor [long]$qb
            if ($qhist.ContainsKey($qkey)) { $qhist[$qkey] = [long]$qhist[$qkey] + 1 } else { $qhist[$qkey] = 1 }
        }
    }

    $avgR = [Math]::Round($sumR / $total, 2)
    $avgG = [Math]::Round($sumG / $total, 2)
    $avgB = [Math]::Round($sumB / $total, 2)
    $avgL = [Math]::Round($sumL / $total, 2)
    $avgHex = '{0:X2}{1:X2}{2:X2}' -f [int][Math]::Round($avgR), [int][Math]::Round($avgG), [int][Math]::Round($avgB)
    $blackPct = [Math]::Round(100 * $black / $total, 2)
    $darkPct = [Math]::Round(100 * $dark / $total, 2)
    $whitePct = [Math]::Round(100 * $white / $total, 2)

    Write-Output "image=$($img.Width)x$($img.Height)"
    Write-Output "game_rect=$($rect.X),$($rect.Y),$($rect.W),$($rect.H)"
    Write-Output "pixels=$total distinct_colors=$($hist.Count)"
    Write-Output "avg_rgb=($avgR,$avgG,$avgB) avg_hex=#$avgHex avg_luma=$avgL"
    Write-Output "range_r=($minR..$maxR) range_g=($minG..$maxG) range_b=($minB..$maxB)"
    Write-Output "thresholds black=max(rgb)<=8 dark=luma<64 white=min(rgb)>=224"
    Write-Output "black=$blackPct% dark=$darkPct% white=$whitePct%"

    Write-Output "dominant_color_buckets_top=$TopColors quant_step=$QuantStep"
    $rank = 0
    foreach ($entry in ($qhist.GetEnumerator() | Sort-Object -Property Value -Descending | Select-Object -First $TopColors)) {
        [int]$qr = [int](($entry.Key -shr 10) -band 0x1F)
        [int]$qg = [int](($entry.Key -shr 5) -band 0x1F)
        [int]$qb = [int]($entry.Key -band 0x1F)
        [int]$cr = [int]($qr * $QuantStep + ($QuantStep / 2))
        [int]$cg = [int]($qg * $QuantStep + ($QuantStep / 2))
        [int]$cb = [int]($qb * $QuantStep + ($QuantStep / 2))
        $hex = '{0:X2}{1:X2}{2:X2}' -f $cr, $cg, $cb
        $pct = [Math]::Round(100 * [long]$entry.Value / $total, 2)
        Write-Output ("dominant[{0}]=~#{1} (~{2},{3},{4}) count={5} pct={6}%" -f $rank, $hex, $cr, $cg, $cb, $entry.Value, $pct)
        $rank++
    }

    Write-Output "sample_grid=${GridCols}x${GridRows} format=RRGGBB (cell centers)"
    for ($gy = 0; $gy -lt $GridRows; $gy++) {
        $cells = @()
        for ($gx = 0; $gx -lt $GridCols; $gx++) {
            [int]$sx = [int]((($gx + 0.5) * $crop.Width) / $GridCols)
            [int]$sy = [int]((($gy + 0.5) * $crop.Height) / $GridRows)
            $i = ($sy * $data.Stride) + ($sx * 4)
            $cells += ('{0:X2}{1:X2}{2:X2}' -f [int]$bytes[$i + 2], [int]$bytes[$i + 1], [int]$bytes[$i])
        }
        Write-Output ("grid[{0}]={1}" -f $gy, ($cells -join ' '))
    }
}
finally {
    if ($null -ne $crop) { $crop.Dispose() }
    if ($null -ne $img) { $img.Dispose() }
}

