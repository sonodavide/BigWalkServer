# Big Walk dedicated server on Windows (BepInEx + BigWalkServer plugin; no Wine needed).
# Settings come from server.env in the repository folder (see server.env.example), or the environment.
# Runs until the server quits; shows the BepInEx log meanwhile. Ctrl+C asks the server to save and quit.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$cfg = Get-ServerSettings
$GameDir = $cfg.GAME_DIR
$exe = Join-Path $GameDir 'Big Walk.exe'
if (-not (Test-Path -LiteralPath $exe)) { Stop-Script "No Big Walk.exe in $GameDir. Run windows\install.bat first." }
if (-not (Test-Path -LiteralPath (Join-Path $GameDir 'winhttp.dll'))) {
    Stop-Script "BepInEx is not installed in $GameDir. Run windows\install.bat first."
}
$running = @(Get-ServerProcess $GameDir)
if ($running.Count -gt 0) {
    Stop-Script ("A Big Walk server from $GameDir is already running (process $($running[0].Id)). " +
        'Stop it first with windows\stop-server.bat.')
}

$runDir = Join-Path $Root 'run'
[void][IO.Directory]::CreateDirectory($runDir)
[void][IO.Directory]::CreateDirectory($cfg.SAVE_DIR)
[IO.File]::WriteAllText((Join-Path $GameDir 'steam_appid.txt'), $AppId)
if (-not (Install-Plugin $GameDir)) { Write-Warn "plugin\BigWalkServer.dll not found: using the one already in the game folder." }
Disable-BepInExConsole $GameDir

$gameArgs = @('-batchmode', '-nographics', '-dedicated', '-nosteam',
    '-port', $cfg.PORT, '-players', $cfg.PLAYERS, '-maxplayers', $cfg.MAXPLAYERS,
    '-world', $cfg.WORLD, '-savedir', $cfg.SAVE_DIR,
    '-tickrate', $cfg.TICKRATE, '-idlefps', $cfg.IDLEFPS)
if ($cfg.PASSWORD -ne '') { $gameArgs += @('-password', $cfg.PASSWORD) }
$gameArgs += @('-logFile', (Join-Path $runDir 'unity.log'))

# BepInEx writes a fresh log on every start; remove the old one so only this run is shown.
$log = Join-Path $GameDir 'BepInEx\LogOutput.log'
try { [IO.File]::Delete($log) } catch { }

Write-Step "Starting the Big Walk server: world '$($cfg.WORLD)', UDP port $($cfg.PORT)"
Write-Host '    The first start takes several minutes (BepInEx prepares itself). Ready when the log says SERVER READY.'
Write-Host '    Stop it with Ctrl+C here, or windows\stop-server.bat (both save the world first).'
Write-Host ''

# The game is a GUI program: Start-Process + wait, since running it directly would not wait.
$p = Start-Process -FilePath $exe -ArgumentList (ConvertTo-ArgString $gameArgs) -WorkingDirectory $GameDir -PassThru
$null = $p.Handle      # keeps the process handle, so ExitCode is available after it exits

$reader = $null
function Show-NewLog {
    if ($null -eq $script:reader -and (Test-Path -LiteralPath $log)) {
        try {
            $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete   # BepInEx keeps writing to it
            $fs = [IO.FileStream]::new($log, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
            $script:reader = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8)
        } catch { $script:reader = $null }
    }
    if ($null -ne $script:reader) {
        $chunk = $script:reader.ReadToEnd()
        if ($chunk.Length -gt 0) { [Console]::Write($chunk) }
    }
}

try {
    while (-not $p.WaitForExit(1000)) { Show-NewLog }
} finally {
    if (-not $p.HasExited) {
        # Ctrl+C or the window being closed: ask for a clean stop (save, then quit) and give it time.
        Request-ServerStop $GameDir
        Write-Host ''
        Write-Step 'Stop requested; waiting for the server to save and quit...'
        if (-not $p.WaitForExit(90000)) { Write-Warn 'The server is still running. Try windows\stop-server.bat' }
    }
    Show-NewLog
    if ($null -ne $reader) { $reader.Dispose() }
}

$code = $p.ExitCode
if ($null -eq $code) { $code = 0 }
Write-Host ''
Write-Step "Server stopped (exit code $code). Unity log: $runDir\unity.log"
exit $code
