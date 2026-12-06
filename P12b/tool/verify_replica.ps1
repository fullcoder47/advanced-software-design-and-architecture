$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
function Check-Exit { if ($LASTEXITCODE -ne 0) { throw "Command failed: $LASTEXITCODE" } }
$base = 'http://localhost:5080'
$state = docker compose exec -T db psql -U hotel -d hotel -Atc "SELECT state || ':' || sync_state FROM pg_stat_replication;"; Check-Exit
if ($state -notcontains 'streaming:async') { throw 'Expected streaming:async; start replica and reset sync settings first.' }
Write-Host 'Primary reports streaming:async'
$recovery = docker compose exec -T replica psql -U hotel -d hotel -Atc "SELECT pg_is_in_recovery();"; Check-Exit
if ($recovery -notcontains 't') { throw 'Replica is not in recovery.' }
$year = 2035 + (Get-Random -Minimum 0 -Maximum 100)
$body = @{guestName='P12 Demo';guestEmail='demo@example.com';room='R7';checkIn="$year-11-12";checkOut="$year-11-14"} | ConvertTo-Json -Compress
$session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$key = [guid]::NewGuid().ToString()
$id = $null
function Expect-Replica404($uri, $webSession) {
  try {
    if ($null -eq $webSession) { Invoke-WebRequest -UseBasicParsing -Uri $uri | Out-Null }
    else { Invoke-WebRequest -UseBasicParsing -Uri $uri -WebSession $webSession | Out-Null }
    throw 'Expected 404 while replica replay is paused'
  } catch {
    $response = $_.Exception.Response
    if ($null -eq $response -or [int]$response.StatusCode -ne 404) { throw }
    if ($response.Headers['Hotel-Read-From'] -ne 'replica') { throw '404 did not come from replica' }
  }
}
docker compose exec -T replica psql -U hotel -d hotel -c "SELECT pg_wal_replay_pause();"; Check-Exit
try {
  # Wait until the recovery process has actually paused.
  $paused = $false
  foreach ($attempt in 1..20) {
    $pauseState = docker compose exec -T replica psql -U hotel -d hotel -Atc "SELECT pg_get_wal_replay_pause_state();"; Check-Exit
    if ($pauseState -contains 'paused') { $paused = $true; break }
    Start-Sleep -Milliseconds 250
  }
  if (-not $paused) { throw 'Replica replay did not pause' }
  $post = Invoke-WebRequest -UseBasicParsing -Uri "$base/reservations" -Method POST -ContentType 'application/json' -Body $body -Headers @{'Idempotency-Key'=$key} -WebSession $session
  $id = ($post.Content | ConvertFrom-Json).id
  if ($post.StatusCode -ne 201) { throw 'Expected booking 201' }
  Write-Host "POST: 201, $id"
  $own = Invoke-WebRequest -UseBasicParsing -Uri "$base/reservations/$id" -WebSession $session
  if ($own.StatusCode -ne 200 -or $own.Headers['Hotel-Read-From'] -ne 'primary') { throw 'Expected own read on primary' }
  Write-Host 'Own read: 200 primary'
  Expect-Replica404 "$base/reservations/$id" $null
  Write-Host 'No cookie: 404 replica'
  Start-Sleep -Seconds 6
  Expect-Replica404 "$base/reservations/$id" $session
  Write-Host 'Expired cookie: 404 replica'
  $repeat = Invoke-WebRequest -UseBasicParsing -Uri "$base/reservations" -Method POST -ContentType 'application/json' -Body $body -Headers @{'Idempotency-Key'=$key}
  if (($repeat.Content | ConvertFrom-Json).id -ne $id) { throw 'Idempotency failed' }
  Write-Host 'Same key: same reservation'
} finally {
  docker compose exec -T replica psql -U hotel -d hotel -c "SELECT pg_wal_replay_resume();"
  if ($id) { Invoke-WebRequest -UseBasicParsing -Method DELETE -Uri "$base/reservations/$id" | Out-Null }
}
Write-Host 'Paused-replay demo passed. Booking cancelled; replay resumed.'
