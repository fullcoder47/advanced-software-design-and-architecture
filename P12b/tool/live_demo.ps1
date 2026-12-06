$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$base = 'http://localhost:5080'
function Assert($condition, $message) { if (-not $condition) { throw $message } }
function Request($method,$path,$body=$null,$headers=@{}) {
    $args = @{UseBasicParsing=$true; Uri="$base$path"; Method=$method; Headers=$headers; TimeoutSec=20}
    if($null -ne $body){$args.ContentType='application/json';$args.Body=($body | ConvertTo-Json -Depth 8 -Compress)}
    try { $r=Invoke-WebRequest @args; return @{Code=[int]$r.StatusCode; Body=$r.Content; Headers=$r.Headers} }
    catch { if($null -eq $_.Exception.Response){throw}; return @{Code=[int]$_.Exception.Response.StatusCode;Body=$_.ErrorDetails.Message;Headers=$_.Exception.Response.Headers} }
}
function Sql($service,$database,$statement) {
    $value = docker compose exec -T $service psql -U hotel -d $database -At -v ON_ERROR_STOP=1 -c $statement
    if ($LASTEXITCODE -ne 0) { throw "SQL failed: $statement" }
    return ($value -join "`n").Trim()
}
Assert ((Sql 'payments' 'payments' "SELECT balance FROM accounts WHERE guest_email='maya@example.com'") -eq '500.00') 'Use a fresh disposable lab with Maya balance 500. Do not reset real data.'
Assert ((Sql 'db' 'hotel' 'SELECT count(*) FROM reservations') -eq '0') 'Use a fresh lab with no bookings.'
$maya=@{guestName='Maya';guestEmail='maya@example.com';room='R7';checkIn='2026-11-12';checkOut='2026-11-14'}
$ali=@{guestName='Ali';guestEmail='ali@example.com';room='R8';checkIn='2026-11-12';checkOut='2026-11-14'}
$headers=@{'Idempotency-Key'='live-demo-maya'}
$book=Request POST '/reservations' $maya $headers
Assert ($book.Code -eq 201) "Expected 201, got $($book.Code): $($book.Body)"
$id=($book.Body|ConvertFrom-Json).id
$retry=Request POST '/reservations' $maya $headers
Assert ($retry.Code -eq 201 -and ($retry.Body|ConvertFrom-Json).id -eq $id) 'Retry must return same reservation'
$declined=Request POST '/reservations' $ali @{'Idempotency-Key'='live-demo-ali'}
Assert ($declined.Code -eq 402) "Expected Ali 402, got $($declined.Code)"
Assert ((Sql 'payments' 'payments' "SELECT balance FROM accounts WHERE guest_email='maya@example.com'") -eq '260.00') 'Maya should be charged exactly 240 EUR'
Assert ((Sql 'payments' 'payments' "SELECT balance FROM accounts WHERE guest_email='ali@example.com'") -eq '100.00') 'Ali must not lose money'
Assert ((Sql 'db' 'hotel' "SELECT count(*) FROM reservations WHERE status='Confirmed'") -eq '1') 'Only one confirmed reservation'
Write-Host "PASS: 201, same retry id $id, 402, balances 260/100" -ForegroundColor Green

Assert ((Sql 'payments' 'payments' "SELECT count(*) FROM payments WHERE reservation_id='$id'") -eq '1') 'One deposit receipt'
Assert ((Sql 'db' 'hotel' "SELECT decision FROM decisions WHERE reservation_id='$id'") -eq 'commit') 'Commit decision missing'
Assert ((Sql 'db' 'hotel' 'SELECT count(*) FROM pg_prepared_xacts') -eq '0') 'Unexpected prepared transaction'
Assert ((Sql 'payments' 'payments' 'SELECT count(*) FROM pg_prepared_xacts') -eq '0') 'Unexpected prepared payment'
Write-Host 'PASS: coordinator decision and both databases committed' -ForegroundColor Green
