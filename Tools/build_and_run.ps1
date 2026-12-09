param([string]$Tag = 'b', [switch]$NoRun)
$ErrorActionPreference = 'Continue'
$proj = 'C:\Projects\Granny_Vita'
$log = "$proj\build_$Tag.log"
& "C:\Program Files\Unity\Editor\Unity.exe" -batchmode -nographics -quit -projectPath $proj -buildTarget PSP2 -executeMethod AutoBuilder.BuildVita -logFile $log | Out-Null
Select-String -Path $log -Pattern '\[AutoBuilder\]|error CS' | Select -First 20 | % Line
"unknown-channel warnings: " + (Select-String -Path $log -Pattern 'Unknown shader channel count').Count
if (-not (Test-Path "$proj\Builds\PSP2_Raw\PSP2_Raw.self")) { 'NO PLAYER'; exit 1 }
uv run --python 3.15 "C:\PSVITA\UnityTools.py" -i "$proj\Builds\PSP2_Raw" -o "$proj\Builds\PSP2_Raw" -f -u -r -p *> "$proj\Builds\pack.log"
"vpk bytes: " + (Get-Item "$proj\Builds\PSP2_Raw.vpk").Length
if ($NoRun) { exit 0 }
Get-Process Vita3K -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 2
$dst = 'C:\Users\admin\AppData\Roaming\Vita3K\Vita3K\ux0\app\GRMP00001'
if (Test-Path $dst) { Remove-Item -Recurse -Force $dst }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory("$proj\Builds\PSP2_Raw.vpk", $dst)
Invoke-CimMethod Win32_Process -MethodName Create -Arguments @{CommandLine = '"C:\Vita3k\Vita3K.exe" -r GRMP00001'; CurrentDirectory = 'C:\Vita3k'} | Out-Null
'launched'
