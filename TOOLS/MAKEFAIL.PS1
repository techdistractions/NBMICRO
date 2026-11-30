# Evidence when Python cannot be started. No source or DIST modifications.
$ErrorActionPreference = 'Stop'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$dir = Join-Path (Get-Location) "BUILD\LOCAL\$stamp"
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$log = Join-Path $dir 'MAKE.LOG'
$status = Join-Path $dir 'MAKE.JSON'
"FAIL: Python 3.8 or newer could not start via py -3 or python. Project: $(Get-Location)" | Set-Content -LiteralPath $log -Encoding UTF8
@{operation='MAKE'; status='FAIL'; exit_code=1; stage='python preflight'; native_windows='NOT RUN'; reference_dist_unchanged=$true} | ConvertTo-Json | Set-Content -LiteralPath $status -Encoding UTF8
$out = Join-Path (Get-Location) "OUTPUT($stamp).ZIP"
Compress-Archive -LiteralPath @($log,$status) -DestinationPath $out
Write-Host "Evidence: $out"
