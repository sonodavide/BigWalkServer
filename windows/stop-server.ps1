# Asks the Big Walk server to save and quit, then waits for it to exit.
#   stop-server.bat            clean stop (waits up to 90 s)
#   stop-server.bat -Force     clean stop, and end the process if it has not quit in time
param([int]$Timeout = 90, [switch]$Force)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$cfg = Get-ServerSettings
$GameDir = $cfg.GAME_DIR

if (@(Get-ServerProcess $GameDir).Count -eq 0) {
    Write-Host "No Big Walk server is running from $GameDir."
    exit 0
}

Request-ServerStop $GameDir
Write-Host 'Stop requested; waiting for the server to save and quit...'

$deadline = (Get-Date).AddSeconds($Timeout)
while ((Get-Date) -lt $deadline) {
    if (@(Get-ServerProcess $GameDir).Count -eq 0) {
        Write-Host 'Server stopped.'
        exit 0
    }
    Start-Sleep -Seconds 1
}

$left = @(Get-ServerProcess $GameDir)
if ($left.Count -eq 0) { Write-Host 'Server stopped.'; exit 0 }
if ($Force) {
    $left | Stop-Process -Force
    Write-Warn "Server did not stop within $Timeout s: ended it. Progress since the last autosave (every 2 minutes) is lost."
    exit 1
}
Write-Warn "Server did not stop within $Timeout s."
Write-Host '    While it is still starting (the first start takes minutes) it cannot see the request yet:'
Write-Host '    wait for SERVER READY and run this again, or end it now with:  windows\stop-server.bat -Force'
exit 1
