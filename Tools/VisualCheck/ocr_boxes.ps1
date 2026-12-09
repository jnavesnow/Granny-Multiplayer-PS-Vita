param(
    [string]$Path = 'C:\Users\admin\AppData\Local\Temp\opencode\Vita3K.game.png',
    [ValidateRange(1,4)][int]$Scale = 2
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -AssemblyName System.Drawing
$null=[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]
$null=[Windows.Storage.FileAccessMode,Windows.Storage,ContentType=WindowsRuntime]
$null=[Windows.Storage.Streams.IRandomAccessStream,Windows.Storage,ContentType=WindowsRuntime]
$null=[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics,ContentType=WindowsRuntime]
$null=[Windows.Graphics.Imaging.SoftwareBitmap,Windows.Graphics,ContentType=WindowsRuntime]
$null=[Windows.Media.Ocr.OcrEngine,Windows.Media,ContentType=WindowsRuntime]
$null=[Windows.Media.Ocr.OcrResult,Windows.Media,ContentType=WindowsRuntime]

function Await-WinRtOperation {
    param($Operation,[type]$ResultType)
    $method=[System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and $_.GetGenericArguments().Count -eq 1 -and
        $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.IsGenericType -and
        $_.GetParameters()[0].ParameterType.GetGenericTypeDefinition().Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
    $task=$method.MakeGenericMethod($ResultType).Invoke($null,@($Operation))
    return $task.GetAwaiter().GetResult()
}
function Get-GameRect {
    param([int]$Width,[int]$Height)
    $scale = [Math]::Min($Width/960.0,$Height/544.0)
    $q = [Math]::Round($scale*4.0)/4.0
    if($q -ge 1.0 -and [Math]::Abs($Width-960.0*$q) -le 4 -and [Math]::Abs($Height-544.0*$q) -le 4){
        return @{X=0;Y=0;W=$Width;H=$Height}
    }
    if($Width -ge 960 -and $Height -ge 544){
        $candidate=[Math]::Min(($Width-32)/960.0,($Height-88)/544.0)
        if($candidate -lt 1.0){$candidate=1.0}
        $s=[Math]::Floor($candidate*4.0)/4.0
        $x=16; $y=72; $w=[int][Math]::Round(960.0*$s); $h=[int][Math]::Round(544.0*$s)
        if($x+$w -gt $Width){$x=[Math]::Max(0,$Width-$w)}
        if($y+$h -gt $Height){$y=[Math]::Max(0,$Height-$h)}
        return @{X=$x;Y=$y;W=$w;H=$h}
    }
    return @{X=0;Y=0;W=$Width;H=$Height}
}
function New-ScaledGameImage {
    param([string]$Source,[string]$Dest,[int]$Scale)
    $img=$null;$crop=$null;$scaled=$null;$gfx=$null
    try{
        $img=[Drawing.Bitmap]::FromFile($Source)
        $rect=Get-GameRect $img.Width $img.Height
        $crop=$img.Clone([Drawing.Rectangle]::new($rect.X,$rect.Y,$rect.W,$rect.H),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $scaled=New-Object Drawing.Bitmap ($rect.W*$Scale),($rect.H*$Scale),([Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $gfx=[Drawing.Graphics]::FromImage($scaled)
        $gfx.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $gfx.DrawImage($crop,[Drawing.Rectangle]::new(0,0,$scaled.Width,$scaled.Height),0,0,$crop.Width,$crop.Height,[Drawing.GraphicsUnit]::Pixel)
        $scaled.Save($Dest,[Drawing.Imaging.ImageFormat]::Png)
        return $rect
    } finally {
        if($gfx){$gfx.Dispose()}; if($scaled){$scaled.Dispose()}; if($crop){$crop.Dispose()}; if($img){$img.Dispose()}
    }
}
$workDir = Join-Path $env:TEMP 'vita_visual_check'
New-Item -ItemType Directory -Path $workDir -Force | Out-Null
$work=Join-Path $workDir ("ocr_boxes_{0}_{1}.png" -f $PID,[guid]::NewGuid().ToString('N').Substring(0,8))
try{
    $rect=New-ScaledGameImage $Path $work $Scale
    $file=Await-WinRtOperation ([Windows.Storage.StorageFile]::GetFileFromPathAsync($work)) ([Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime])
    $stream=Await-WinRtOperation ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream,Windows.Storage,ContentType=WindowsRuntime])
    $decoder=Await-WinRtOperation ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics,ContentType=WindowsRuntime])
    $bitmap=Await-WinRtOperation ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap,Windows.Graphics,ContentType=WindowsRuntime])
    $engine=[Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    $result=Await-WinRtOperation ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult,Windows.Media,ContentType=WindowsRuntime])
    "game_rect=$($rect.X),$($rect.Y),$($rect.W),$($rect.H) scale=$Scale"
    foreach($line in $result.Lines){
        foreach($word in $line.Words){
            $r=$word.BoundingRect
            $gx=[int][Math]::Round($r.X/$Scale)+$rect.X
            $gy=[int][Math]::Round($r.Y/$Scale)+$rect.Y
            $gw=[int][Math]::Round($r.Width/$Scale)
            $gh=[int][Math]::Round($r.Height/$Scale)
            "word='$($word.Text)' game=$gx,$gy,${gw}x${gh} center=$([int]($gx+$gw/2)),$([int]($gy+$gh/2))"
        }
    }
} finally { Remove-Item -LiteralPath $work -Force -ErrorAction SilentlyContinue }

