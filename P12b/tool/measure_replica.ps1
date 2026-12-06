$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$log = 'docs/replica-lag-output.txt'
"Measured at $(Get-Date -Format o)" | Set-Content -Encoding utf8 $log
foreach ($i in 1..3) {
  "RUN $i" | Tee-Object -FilePath $log -Append
  Get-Content -Raw tool/measure_replica.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U hotel -d hotel | Tee-Object -FilePath $log -Append
  if ($LASTEXITCODE -ne 0) { throw "Measurement failed: $LASTEXITCODE" }
  Start-Sleep -Seconds 2
}
Write-Host "Real output saved to $log. Copy the results into docs/replica-lag.md."
