param(
    [string]$Path = 'C:\Users\admin\AppData\Local\Temp\opencode\Vita3K.game.png',
    [ValidateSet('Both', 'Full', 'Game')][string]$Mode = 'Both',
    [ValidateRange(1, 4)][int]$Scale = 2
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -AssemblyName System.Drawing

# Correct WinRT type projections. ocr_shot.ps1 previously used Windows.Foundation
# for OcrEngine; the type lives in Windows.Media.Ocr / Windows.Media.winmd.
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.FileAccessMode, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStream, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Media, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrResult, Windows.Media, ContentType = WindowsRuntime]

function Await-WinRtOperation {
    param($Operation, [type]$ResultType)

    # PowerShell 5.1 cannot invoke generic methods with ::Method[T](), and
    # extension methods are not discovered on WinRT __ComObject instances.
    # Call System.WindowsRuntimeSystemExtensions.AsTask<T>() by reflection.
    $method = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and
        $_.IsGenericMethodDefinition -and
        $_.GetGenericArguments().Count -eq 1 -and
        $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.IsGenericType -and
        $_.GetParameters()[0].ParameterType.GetGenericTypeDefinition().Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
    if ($null -eq $method) { throw 'Could not find AsTask<T>(IAsyncOperation<T>)' }

    $task = $method.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    return $task.GetAwaiter().GetResult()
}

function Get-GameRect {
    param([int]$Width, [int]$Height)

    # A cropped game image already contains only the 960x544 client scaled by S.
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

function Invoke-WinRtOcr {
    param([string]$ImagePath)

    $file = Await-WinRtOperation `
        ([Windows.Storage.StorageFile]::GetFileFromPathAsync($ImagePath)) `
        ([Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime])
    $stream = Await-WinRtOperation `
        ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) `
        ([Windows.Storage.Streams.IRandomAccessStream, Windows.Storage, ContentType = WindowsRuntime])
    $decoder = Await-WinRtOperation `
        ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) `
        ([Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime])
    $bitmap = Await-WinRtOperation `
        ($decoder.GetSoftwareBitmapAsync()) `
        ([Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics, ContentType = WindowsRuntime])

    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    if ($null -eq $engine) { throw 'No Windows OCR engine available for the current user profile languages' }

    $result = Await-WinRtOperation `
        ($engine.RecognizeAsync($bitmap)) `
        ([Windows.Media.Ocr.OcrResult, Windows.Media, ContentType = WindowsRuntime])
    return $result.Text
}

function New-ScaledGameImage {
    param([string]$SourcePath, [string]$DestinationPath, [int]$Scale)

    $img = $null; $crop = $null; $scaled = $null; $gfx = $null
    try {
        $img = [System.Drawing.Bitmap]::FromFile($SourcePath)
        $rect = Get-GameRect -Width $img.Width -Height $img.Height
        $crop = $img.Clone(
            [System.Drawing.Rectangle]::new($rect.X, $rect.Y, $rect.W, $rect.H),
            [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
        )
        $newW = [int]($rect.W * $Scale)
        $newH = [int]($rect.H * $Scale)
        $scaled = New-Object System.Drawing.Bitmap($newW, $newH, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $gfx = [System.Drawing.Graphics]::FromImage($scaled)
        $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $gfx.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $gfx.DrawImage(
            $crop,
            [System.Drawing.Rectangle]::new(0, 0, $newW, $newH),
            0, 0, $crop.Width, $crop.Height,
            [System.Drawing.GraphicsUnit]::Pixel
        )
        $scaled.Save($DestinationPath, [System.Drawing.Imaging.ImageFormat]::Png)
        return $rect
    }
    finally {
        if ($null -ne $gfx) { $gfx.Dispose() }
        if ($null -ne $scaled) { $scaled.Dispose() }
        if ($null -ne $crop) { $crop.Dispose() }
        if ($null -ne $img) { $img.Dispose() }
    }
}

$langs = ([Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages | ForEach-Object { $_.LanguageTag }) -join ','
Write-Output "ocr_languages=$langs"

if ($Mode -ne 'Game') {
    Write-Output '--- OCR (full screenshot, incl. window title) ---'
    Invoke-WinRtOcr -ImagePath $Path
}

if ($Mode -ne 'Full') {
    $workDir = Join-Path $env:TEMP 'vita_visual_check'
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null
    $workPath = Join-Path $workDir ("ocr_game_{0}x_{1}_{2}.png" -f $Scale, $PID, [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        $rect = New-ScaledGameImage -SourcePath $Path -DestinationPath $workPath -Scale $Scale
        Write-Output "game_rect=$($rect.X),$($rect.Y),$($rect.W),$($rect.H)"
        Write-Output "--- OCR (game area, ${Scale}x upscaled) ---"
        Invoke-WinRtOcr -ImagePath $workPath
    }
    finally {
        Remove-Item -LiteralPath $workPath -Force -ErrorAction SilentlyContinue
    }
}

