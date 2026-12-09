param(
    [Parameter(Mandatory=$true)][string]$SessionDir,
    [string]$OutputHtml,
    [string]$ReportTitle = 'Vita3K Visual Check'
)
$ErrorActionPreference = 'Stop'
$SessionDir = [System.IO.Path]::GetFullPath($SessionDir)
if (-not (Test-Path -LiteralPath $SessionDir)) { throw "Session directory not found: $SessionDir" }
if (-not $OutputHtml) { $OutputHtml = Join-Path $SessionDir 'report.html' }

function HtmlEncodeText([string]$s) { [System.Net.WebUtility]::HtmlEncode($s) }

$manifestPath = Join-Path $SessionDir 'manifest.tsv'
$rows = @()
if (Test-Path -LiteralPath $manifestPath) {
    foreach ($line in (Get-Content -LiteralPath $manifestPath)) {
        if (-not $line.Trim()) { continue }
        $parts = $line -split "`t"
        if ($parts.Count -lt 4) { continue }
        $rows += [pscustomobject]@{
            Index  = $parts[0]
            Name   = $parts[1]
            Full   = $parts[2]
            Crop   = $parts[3]
            Metrics = if ($parts.Count -gt 4) { $parts[4] } else { '' }
            Note   = if ($parts.Count -gt 5) { $parts[5] } else { '' }
        }
    }
}
if ($rows.Count -eq 0) {
    $i = 0
    foreach ($png in (Get-ChildItem -LiteralPath $SessionDir -File -Filter '*.png' | Sort-Object Name)) {
        if ($png.Name -like '*.game.png') { continue }
        $i++
        $crop = Join-Path $SessionDir ($png.BaseName + '.game.png')
        $metrics = Join-Path $SessionDir ($png.BaseName + '.metrics.txt')
        $rows += [pscustomobject]@{
            Index = $i; Name = $png.BaseName; Full = $png.Name
            Crop = if (Test-Path -LiteralPath $crop) { [IO.Path]::GetFileName($crop) } else { '' }
            Metrics = if (Test-Path -LiteralPath $metrics) { [IO.Path]::GetFileName($metrics) } else { '' }
            Note = ''
        }
    }
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('<!doctype html><html><head><meta charset="utf-8">')
[void]$sb.AppendLine('<title>' + (HtmlEncodeText $ReportTitle) + '</title>')
[void]$sb.AppendLine('<style>')
[void]$sb.AppendLine('body{background:#121212;color:#eee;font:14px/1.45 Segoe UI,Arial,sans-serif;margin:24px}')
[void]$sb.AppendLine('h1{font-size:24px;margin:0 0 4px} h2{font-size:18px;margin:28px 0 10px;border-bottom:1px solid #333;padding-bottom:6px}')
[void]$sb.AppendLine('.grid{display:flex;flex-wrap:wrap;gap:16px} .card{background:#1d1d1d;border:1px solid #333;border-radius:8px;padding:12px;width:520px;box-sizing:border-box}')
[void]$sb.AppendLine('.card img{width:100%;height:auto;border:1px solid #333;background:#000;cursor:zoom-in} .meta{color:#aaa;font-size:12px;margin-top:6px} pre{max-height:170px;overflow:auto;background:#0d0d0d;padding:8px;border:1px solid #2a2a2a;white-space:pre-wrap;font-size:11px}')
[void]$sb.AppendLine('a{color:#8ecbff} .note{color:#ffd27f}</style></head><body>')
[void]$sb.AppendLine('<h1>' + (HtmlEncodeText $ReportTitle) + '</h1>')
[void]$sb.AppendLine('<div class="meta">Session: ' + (HtmlEncodeText $SessionDir) + ' | Generated: ' + (HtmlEncodeText (Get-Date).ToString('s')) + ' | Frames: ' + $rows.Count + '</div>')
[void]$sb.AppendLine('<h2>Frames</h2><div class="grid">')
foreach ($r in $rows) {
    [void]$sb.AppendLine('<div class="card">')
    [void]$sb.AppendLine('<div><strong>' + (HtmlEncodeText $r.Index) + '. ' + (HtmlEncodeText $r.Name) + '</strong>' + $(if ($r.Note) { ' <span class="note">' + (HtmlEncodeText $r.Note) + '</span>' } else { '' }) + '</div>')
    $img = if ($r.Crop) { $r.Crop } else { $r.Full }
    [void]$sb.AppendLine('<a href="' + (HtmlEncodeText $r.Full) + '"><img src="' + (HtmlEncodeText $img) + '" alt="' + (HtmlEncodeText $r.Name) + '"></a>')
    [void]$sb.AppendLine('<div class="meta"><a href="' + (HtmlEncodeText $r.Full) + '">full</a>' + $(if ($r.Crop) { ' | <a href="' + (HtmlEncodeText $r.Crop) + '">game crop</a>' } else { '' }) + '</div>')
    if ($r.Metrics -and (Test-Path -LiteralPath (Join-Path $SessionDir $r.Metrics))) {
        $text = Get-Content -LiteralPath (Join-Path $SessionDir $r.Metrics) -Raw
        [void]$sb.AppendLine('<pre>' + (HtmlEncodeText $text) + '</pre>')
    }
    [void]$sb.AppendLine('</div>')
}
[void]$sb.AppendLine('</div>')

$exportDir = Join-Path $SessionDir 'export'
if (Test-Path -LiteralPath $exportDir) {
    $tex = @(Get-ChildItem -LiteralPath $exportDir -File -Force | Where-Object { $_.Extension -in @('.png','.dds') } | Sort-Object Name)
    $big = @($tex | Where-Object { $_.Name -like '*.png' -and $_.Length -gt 100000 })
    [void]$sb.AppendLine('<h2>Exported textures</h2>')
    [void]$sb.AppendLine('<div class="meta">files=' + $tex.Count + ' large_png_over_100KB=' + $big.Count + '</div><div class="grid">')
    foreach ($f in ($tex | Select-Object -First 40)) {
        [void]$sb.AppendLine('<div class="card"><a href="export/' + (HtmlEncodeText $f.Name) + '"><img src="export/' + (HtmlEncodeText $f.Name) + '"></a><div class="meta">' + (HtmlEncodeText $f.Name) + ' ' + $f.Length + ' bytes</div></div>')
    }
    [void]$sb.AppendLine('</div>')
}

[void]$sb.AppendLine('</body></html>')
[IO.File]::WriteAllText($OutputHtml, $sb.ToString(), [Text.Encoding]::UTF8)
"report=$OutputHtml"
"frames=$($rows.Count)"

