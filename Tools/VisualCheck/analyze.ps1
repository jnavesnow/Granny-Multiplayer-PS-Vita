param(
    [Parameter(Mandatory=$true)][string]$Path,
    [ValidateSet('Both', 'Full', 'Game')][string]$OcrMode = 'Both',
    [ValidateRange(1, 4)][int]$OcrScale = 2,
    [int]$TopColors = 8,
    [int]$GridCols = 10,
    [int]$GridRows = 6,
    [string]$OutFile
)
$ErrorActionPreference = 'Stop'
$fullPath = [System.IO.Path]::GetFullPath($Path)
if (-not (Test-Path -LiteralPath $fullPath)) { throw "Screenshot not found: $fullPath" }

$lines = @()
$lines += & (Join-Path $PSScriptRoot 'ocr_shot.ps1') -Path $fullPath -Mode $OcrMode -Scale $OcrScale
$lines += ''
$lines += & (Join-Path $PSScriptRoot 'analyze_shot.ps1') -Path $fullPath -TopColors $TopColors -QuantStep 8 -GridCols $GridCols -GridRows $GridRows

if ($OutFile) {
    $lines | Set-Content -LiteralPath $OutFile -Encoding UTF8
    "metrics=$OutFile"
}
else {
    $lines | ForEach-Object { $_ }
}

