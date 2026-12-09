param(
    [Parameter(Mandatory=$true)][string]$A,
    [Parameter(Mandatory=$true)][string]$B,
    [int]$Threshold = 24,
    [int]$MinRegion = 12
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Load-Bitmap([string]$Path) {
    $full = [System.IO.Path]::GetFullPath($Path)
    if (-not [System.IO.File]::Exists($full)) { throw "Screenshot not found: $full" }
    $bmp = [System.Drawing.Bitmap]::FromFile($full)
    $data = $bmp.LockBits(
        [System.Drawing.Rectangle]::new(0, 0, $bmp.Width, $bmp.Height),
        [System.Drawing.Imaging.ImageLockMode]::ReadOnly,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )
    $bytes = New-Object byte[] ($data.Stride * $bmp.Height)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
    $bmp.UnlockBits($data)
    return @{
        Bitmap = $bmp
        Bytes  = $bytes
        Stride = [int]$data.Stride
        Width  = [int]$bmp.Width
        Height = [int]$bmp.Height
    }
}

$ia = Load-Bitmap $A
$ib = Load-Bitmap $B
try {
    $w = [int]$ia['Width']
    $h = [int]$ia['Height']
    if ($w -ne [int]$ib['Width'] -or $h -ne [int]$ib['Height']) {
        throw "size mismatch ${w}x${h} vs $($ib['Width'])x$($ib['Height'])"
    }

    $bytesA = [byte[]]$ia['Bytes']
    $bytesB = [byte[]]$ib['Bytes']
    $strideA = [int]$ia['Stride']
    $strideB = [int]$ib['Stride']
    $changed = New-Object 'bool[]' ($w * $h)
    $count = 0

    for ($y = 0; $y -lt $h; $y++) {
        $ra = [int]($y * $strideA)
        $rb = [int]($y * $strideB)
        for ($x = 0; $x -lt $w; $x++) {
            $ia0 = [int]($ra + ($x * 4))
            $ib0 = [int]($rb + ($x * 4))
            $d = [Math]::Abs([int]$bytesA[$ia0] - [int]$bytesB[$ib0]) +
                 [Math]::Abs([int]$bytesA[$ia0 + 1] - [int]$bytesB[$ib0 + 1]) +
                 [Math]::Abs([int]$bytesA[$ia0 + 2] - [int]$bytesB[$ib0 + 2])
            if ($d -gt $Threshold) {
                $changed[[int]($y * $w + $x)] = $true
                $count++
            }
        }
    }

    "size=${w}x${h} threshold=$Threshold changed=$count pct=$([Math]::Round(100.0 * $count / ($w * $h), 3))%"

    $visited = New-Object 'bool[]' ($w * $h)
    $regions = New-Object System.Collections.Generic.List[object]
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $start = [int]($y * $w + $x)
            if (-not $changed[$start] -or $visited[$start]) { continue }

            $stack = New-Object 'System.Collections.Generic.Stack[int]'
            $stack.Push($start)
            $visited[$start] = $true
            $minX = [int]$x; $maxX = [int]$x; $minY = [int]$y; $maxY = [int]$y; $n = 0

            while ($stack.Count -gt 0) {
                $c = [int]$stack.Pop()
                $cx = [int]($c % $w)
                $cy = [int][Math]::Floor($c / $w)
                $n++
                if ($cx -lt $minX) { $minX = $cx }
                if ($cx -gt $maxX) { $maxX = $cx }
                if ($cy -lt $minY) { $minY = $cy }
                if ($cy -gt $maxY) { $maxY = $cy }

                $nx = [int]$cx - 1
                if ($nx -ge 0) {
                    $ni = [int]($cy * $w + $nx)
                    if ($changed[$ni] -and -not $visited[$ni]) { $visited[$ni] = $true; $stack.Push($ni) }
                }
                $nx = [int]$cx + 1
                if ($nx -lt $w) {
                    $ni = [int]($cy * $w + $nx)
                    if ($changed[$ni] -and -not $visited[$ni]) { $visited[$ni] = $true; $stack.Push($ni) }
                }
                $ny = [int]$cy - 1
                if ($ny -ge 0) {
                    $ni = [int]($ny * $w + $cx)
                    if ($changed[$ni] -and -not $visited[$ni]) { $visited[$ni] = $true; $stack.Push($ni) }
                }
                $ny = [int]$cy + 1
                if ($ny -lt $h) {
                    $ni = [int]($ny * $w + $cx)
                    if ($changed[$ni] -and -not $visited[$ni]) { $visited[$ni] = $true; $stack.Push($ni) }
                }
            }

            if ($n -ge $MinRegion) {
                $regions.Add([pscustomobject]@{
                    N = [int]$n
                    X = [int]$minX
                    Y = [int]$minY
                    W = [int]($maxX - $minX + 1)
                    H = [int]($maxY - $minY + 1)
                })
            }
        }
    }

    foreach ($r in ($regions | Sort-Object -Property N -Descending | Select-Object -First 30)) {
        "region n=$($r.N) rect=$($r.X),$($r.Y),$($r.W)x$($r.H)"
    }
}
finally {
    $ia['Bitmap'].Dispose()
    $ib['Bitmap'].Dispose()
}

