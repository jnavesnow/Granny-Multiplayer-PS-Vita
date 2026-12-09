param(
    [string]$Path = 'C:\Vita3k\vita3k.log',
    [int]$TailBytes = 4194304,
    [string[]]$Patterns = @('invalid_access','EXCEPTION','CreateRoom','OnJoinedRoom','Game Start'),
    [int]$LastLines = 40
)
$ErrorActionPreference = 'Stop'
$stream = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
try {
    $skip = [Math]::Max(0, $stream.Length - $TailBytes)
    [void]$stream.Seek($skip, [IO.SeekOrigin]::Begin)
    $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8, $true)
    $text = $reader.ReadToEnd()
} finally {
    $stream.Dispose()
}
$lines = @($text -split "`r?`n" | Where-Object { $_ })
foreach ($pattern in $Patterns) {
    $count = @($lines | Where-Object { $_.IndexOf($pattern, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count
    "count:$pattern=$count"
}
"tail_lines=$($lines.Count)"
foreach ($line in ($lines | Select-Object -Last $LastLines)) { $line }

