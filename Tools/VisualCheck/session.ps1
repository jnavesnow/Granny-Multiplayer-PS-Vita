param(
    [string]$SessionName,
    [string]$Root = 'C:\Projects\Granny_Vita\Tools\VisualCheck\sessions',
    [string[]]$Steps = @(),
    [string]$Plan,
    [switch]$ClearExport,
    [switch]$NoCollectExport,
    [switch]$NoReport
)
$ErrorActionPreference = 'Stop'

if (-not $SessionName) { $SessionName = 'session_' + (Get-Date).ToString('yyyyMMdd_HHmmss') }
$sessionDir = Join-Path $Root $SessionName
New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null

$allSteps = @()
if ($Plan) {
    if (-not (Test-Path -LiteralPath $Plan)) { throw "Plan not found: $Plan" }
    foreach ($line in (Get-Content -LiteralPath $Plan)) {
        $t = $line.Trim()
        if ($t -and -not $t.StartsWith('#')) { $allSteps += $t }
    }
}
$allSteps += $Steps
if ($allSteps.Count -eq 0) {
    $allSteps += 'capture:boot'
    $allSteps += 'wait:3'
    $allSteps += 'capture:boot_settled'
}

if ($ClearExport) {
    $export = 'C:\Vita3k\textures\export'
    if (Test-Path -LiteralPath $export) { Get-ChildItem -LiteralPath $export -Recurse -File -Force | Remove-Item -Force -ErrorAction SilentlyContinue }
    "cleared_export=$export"
}

$manifestPath = Join-Path $sessionDir 'manifest.tsv'
Set-Content -LiteralPath $manifestPath -Value "Index`tName`tFull`tCrop`tMetrics`tNote" -Encoding UTF8
$rows = @()
$idx = 0

foreach ($step in $allSteps) {
    $pos = $step.IndexOf(':')
    if ($pos -lt 1) { throw "Bad step: $step" }
    $cmd = $step.Substring(0, $pos).Trim().ToLowerInvariant()
    $arg = $step.Substring($pos + 1).Trim()
    "step=$step"

    switch ($cmd) {
        'capture' {
            $idx++
            $name = '{0:d2}_{1}' -f $idx, ($arg -replace '[^A-Za-z0-9_.-]+','_')
            $cap = & (Join-Path $PSScriptRoot 'capture.ps1') -OutputDir $sessionDir -Name $name
            $cap | ForEach-Object { $_ }
            $fullLine = @($cap | Where-Object { $_ -like 'full=*' } | Select-Object -First 1)
            $cropLine = @($cap | Where-Object { $_ -like 'crop=*' } | Select-Object -First 1)
            $full = if ($fullLine.Count) { ($fullLine[0] -replace '^full=','') } else { '' }
            $crop = if ($cropLine.Count) { ($cropLine[0] -replace '^crop=','') } else { '' }
            $metricsName = $name + '.metrics.txt'
            $metricsPath = Join-Path $sessionDir $metricsName
            $target = if ($crop) { $crop } else { $full }
            if ($target) {
                try {
                    & (Join-Path $PSScriptRoot 'analyze.ps1') -Path $target -OutFile $metricsPath | Out-Null
                }
                catch {
                    "analyze_failed=$($_.Exception.Message)" | Set-Content -LiteralPath $metricsPath -Encoding UTF8
                }
            }
            $row = [pscustomobject]@{
                Index=$idx; Name=$name; Full=[IO.Path]::GetFileName($full); Crop=[IO.Path]::GetFileName($crop)
                Metrics=$metricsName; Note=''
            }
            $rows += $row
            Add-Content -LiteralPath $manifestPath -Value ("{0}`t{1}`t{2}`t{3}`t{4}`t{5}" -f $row.Index,$row.Name,$row.Full,$row.Crop,$row.Metrics,$row.Note) -Encoding UTF8
        }
        'key' {
            & (Join-Path $PSScriptRoot 'send.ps1') -Sequence $arg | ForEach-Object { $_ }
        }
        'keypause' {
            $parts = $arg -split ','
            if ($parts.Count -ne 2) { throw "keypause expects sequence,gapMs: $step" }
            & (Join-Path $PSScriptRoot 'send.ps1') -Sequence $parts[0] -GapMs ([int]$parts[1]) | ForEach-Object { $_ }
        }
        'click' {
            $parts = $arg -split '[,:]'
            if ($parts.Count -ne 2) { throw "click expects X,Y: $step" }
            & (Join-Path $PSScriptRoot 'click.ps1') -X ([int]$parts[0]) -Y ([int]$parts[1]) | ForEach-Object { $_ }
        }
        'wait' {
            $sec = [double]$arg
            Start-Sleep -Milliseconds ([int]($sec * 1000))
            "waited=$sec"
        }
        'note' {
            if ($rows.Count -eq 0) { throw 'note requires a prior capture' }
            $rows[-1].Note = $arg
            $lines = @(Get-Content -LiteralPath $manifestPath)
            $lines[-1] = ("{0}`t{1}`t{2}`t{3}`t{4}`t{5}" -f $rows[-1].Index,$rows[-1].Name,$rows[-1].Full,$rows[-1].Crop,$rows[-1].Metrics,$rows[-1].Note)
            Set-Content -LiteralPath $manifestPath -Value $lines -Encoding UTF8
        }
        default { throw "Unknown step command: $cmd" }
    }
}

if (-not $NoCollectExport) {
    $export = 'C:\Vita3k\textures\export'
    if (Test-Path -LiteralPath $export) {
        $dst = Join-Path $sessionDir 'export'
        New-Item -ItemType Directory -Path $dst -Force | Out-Null
        Get-ChildItem -LiteralPath $export -Recurse -File -Force | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $dst $_.Name) -Force
        }
        "collected_export=$((Get-ChildItem -LiteralPath $dst -File -Force | Measure-Object).Count)"
    }
}

if (-not $NoReport) {
    & (Join-Path $PSScriptRoot 'report.ps1') -SessionDir $sessionDir -ReportTitle $SessionName | ForEach-Object { $_ }
}
"session=$sessionDir"

