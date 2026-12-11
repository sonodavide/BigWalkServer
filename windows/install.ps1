# Big Walk Server installer for Windows.
#   install.bat               set up BepInEx, the plugin and server.env (asks a few questions)
#   install.bat -Task         start the server at every logon (Scheduled Task), and start it now
#   install.bat -RemoveTask   remove that Scheduled Task
#   install.bat -Firewall     allow the UDP port in Windows Firewall (needs an administrator window)
param([switch]$Task, [switch]$RemoveTask, [switch]$Firewall)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

if ($PSVersionTable.PSVersion.Major -lt 5) { Stop-Script 'Windows PowerShell 5.1 or newer is needed (it comes with Windows 10 and 11).' }

$cfg = Get-ServerSettings
$GameDir = $cfg.GAME_DIR

# ---------------------------------------------------------------- -Task / -RemoveTask / -Firewall
if ($Task -or $RemoveTask -or $Firewall) {
    if ($Task -and $RemoveTask) { Stop-Script 'Use either -Task or -RemoveTask, not both.' }

    if ($RemoveTask) {
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
            Write-Step "Scheduled Task '$TaskName' removed."
            Write-Host '    A server that is running now keeps running: stop it with windows\stop-server.bat'
        } else {
            Write-Step "There is no Scheduled Task '$TaskName'."
        }
    }

    if ($Task) {
        if (-not (Test-Path -LiteralPath $EnvFile)) { Stop-Script 'Run windows\install.bat (without -Task) first.' }
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $startScript = Join-Path $PSScriptRoot 'start-server.ps1'
        $action = New-ScheduledTaskAction -Execute $ps -WorkingDirectory $Root `
            -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$startScript`""
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        # No time limit (the default is 3 days), run on battery, restart after a crash.
        $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
            -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew `
            -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal `
            -Settings $settings -Description 'Big Walk dedicated server (BigWalkServer). Stop it with windows\stop-server.bat.' `
            -Force | Out-Null
        Write-Step "Scheduled Task '$TaskName' installed: the server starts when $user logs on."
        if (@(Get-ServerProcess $GameDir).Count -gt 0) {
            Write-Host '    A server is already running, so the task was not started now.'
        } else {
            Start-ScheduledTask -TaskName $TaskName
            Write-Host '    Started it now, in the background.'
        }
        Write-Host "    Log:    Get-Content `"$GameDir\BepInEx\LogOutput.log`" -Wait -Tail 20"
        Write-Host '    Stop:   windows\stop-server.bat   (saves the world first; ending the task alone does not stop the game)'
        Write-Host '    Remove: windows\install.bat -RemoveTask'
    }

    if ($Firewall) {
        $port = $cfg.PORT
        $rule = "Big Walk Server (UDP $port)"
        $cmd = "New-NetFirewallRule -DisplayName '$rule' -Direction Inbound -Protocol UDP -LocalPort $port -Action Allow"
        if (-not (Test-IsAdmin)) {
            Write-Warn 'Opening the firewall needs administrator rights.'
            Write-Host '    Open PowerShell as administrator (right-click Start > Terminal (Admin) or Windows PowerShell (Admin)) and run:'
            Write-Host ''
            Write-Host "    $cmd"
            Write-Host ''
            exit 1
        }
        Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName $rule -Direction Inbound -Protocol UDP -LocalPort $port -Action Allow | Out-Null
        Write-Step "Windows Firewall: inbound UDP $port allowed (rule '$rule')."
        Write-Host "    For friends over the internet, also forward UDP $port on your router to this PC."
    }
    exit 0
}

# ---------------------------------------------------------------- 1. Game files
Write-Step "Checking the game files in $GameDir"
$exe = Join-Path $GameDir 'Big Walk.exe'
if (-not (Test-Path -LiteralPath $exe)) {
    # Where Steam keeps it, if it is in the default Steam library.
    $steamGame = $null
    try {
        $sp = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
        if ($sp) {
            $c = Join-Path ($sp -replace '/', '\') 'steamapps\common\Big Walk'
            if (Test-Path -LiteralPath (Join-Path $c 'Big Walk.exe')) { $steamGame = [IO.Path]::GetFullPath($c) }
        }
    } catch { }

    Write-Host "    Big Walk is not in $GameDir yet. The server runs from its own copy of the game,"
    Write-Host '    so BepInEx never touches the Big Walk you play with.'
    if ($steamGame) {
        Write-Host "    Found your Steam copy: $steamGame"
        $a = Read-Host '    Copy it there now? (a few GB) [Y/n]'
        if ($a -notmatch '^\s*[nN]') {
            Write-Host '    Copying...'
            Copy-Tree $steamGame $GameDir
        }
    }
    if (-not (Test-Path -LiteralPath $exe)) {
        Stop-Script ("Copy the whole Big Walk game folder to $GameDir (so that $exe exists), then run windows\install.bat again.`n" +
            "    In Steam: right-click Big Walk > Manage > Browse local files, and copy that folder.")
    }
}
if ($GameDir -match '\\steamapps\\common\\') {
    Write-Warn 'This is a Steam folder: BepInEx will load in your normal game too. A separate copy in .\game is recommended.'
}
Write-Host '    Found Big Walk.exe'

# ---------------------------------------------------------------- 2. Visual C++ runtime
# The game's Epic Online Services and voice libraries need it. Steam installs it with the game, a fresh
# Windows does not have it: without it players stay on "connecting".
Write-Step 'Checking the Microsoft Visual C++ runtime (2015-2022, x64)'
$sys = Join-Path $env:SystemRoot 'System32'
function Test-VcRuntime { -not (@('vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll') | Where-Object { -not (Test-Path -LiteralPath (Join-Path $sys $_)) }) }
if (Test-VcRuntime) {
    Write-Host '    Already installed'
} else {
    $url = 'https://aka.ms/vs/17/release/vc_redist.x64.exe'
    $vc = Join-Path ([IO.Path]::GetTempPath()) 'vc_redist.x64.exe'
    Write-Host "    Not installed: downloading it from $url"
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $oldProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try { Invoke-WebRequest -Uri $url -OutFile $vc -UseBasicParsing }
    catch { Stop-Script "Could not download the Visual C++ runtime: $($_.Exception.Message)`n    Install it by hand from $url and run windows\install.bat again." }
    finally { $ProgressPreference = $oldProgress }
    Write-Host '    Installing (Windows may ask for administrator permission)...'
    $p = Start-Process -FilePath $vc -ArgumentList '/install', '/passive', '/norestart' -PassThru
    $null = $p.Handle
    $p.WaitForExit()
    Remove-Item -LiteralPath $vc -Force -ErrorAction SilentlyContinue
    # 3010: installed, a restart is pending; 1638: a newer version is already there.
    if (-not (Test-VcRuntime) -and $p.ExitCode -notin 0, 3010, 1638) {
        Stop-Script "The Visual C++ runtime did not install (exit code $($p.ExitCode)). Install it by hand from $url and run windows\install.bat again."
    }
    Write-Host '    Done'
}

# ---------------------------------------------------------------- 3. BepInEx
Write-Step 'Installing BepInEx 6 (be.755)'
if ((Test-Path -LiteralPath (Join-Path $GameDir 'BepInEx\core\BepInEx.Unity.IL2CPP.dll')) -and
    (Test-Path -LiteralPath (Join-Path $GameDir 'dotnet\coreclr.dll'))) {
    Write-Host '    Already installed'
} else {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('bigwalk-bepinex-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($tmp)
    try {
        $zip = Join-Path $tmp 'bepinex.zip'          # Expand-Archive in 5.1 wants a .zip name
        $x = Join-Path $tmp 'x'
        Write-Host "    from $($cfg.BEPINEX_URL)"
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $oldProgress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'     # the 5.1 progress bar makes downloads very slow
        try {
            Invoke-WebRequest -Uri $cfg.BEPINEX_URL -OutFile $zip -UseBasicParsing
            Expand-Archive -LiteralPath $zip -DestinationPath $x -Force
        } catch {
            Stop-Script "Could not download or unpack BepInEx: $($_.Exception.Message)"
        } finally {
            $ProgressPreference = $oldProgress
        }
        $src = [IO.Path]::GetFullPath((Join-Path $x $cfg.BEPINEX_SUBDIR))
        if (-not (Test-Path -LiteralPath (Join-Path $src 'winhttp.dll'))) {
            Stop-Script "Unexpected BepInEx archive layout (no $($cfg.BEPINEX_SUBDIR)\winhttp.dll in the zip)."
        }
        Copy-Tree $src $GameDir
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host '    Done'
}

# ---------------------------------------------------------------- 4. Plugin
Write-Step 'Installing the BigWalkServer plugin'
# Files downloaded with a browser (a repository zip) are blocked by Windows until unblocked.
Get-ChildItem -LiteralPath $PSScriptRoot, (Split-Path -Parent $PluginDll) -File -ErrorAction SilentlyContinue |
    Unblock-File -ErrorAction SilentlyContinue
if (-not (Install-Plugin $GameDir)) { Stop-Script 'plugin\BigWalkServer.dll is missing from this folder.' }
Write-Host '    Done'

# ---------------------------------------------------------------- 5. Settings
function Read-Answer([string]$Question, [string]$Default) {
    $p = $Question
    if ($Default -ne '') { $p += " [$Default]" }
    $a = ([string](Read-Host $p)).Trim()
    if ($a -eq '') { $a = $Default }
    if ($a -match '["$`\\]') { Stop-Script 'Please don''t use " $ ` or \ in settings.' }
    return $a
}
function Read-Number([string]$Question, [string]$Default, [int]$Min, [int]$Max) {
    while ($true) {
        $a = Read-Answer $Question $Default
        if ($a -match '^\d{1,6}$' -and [int]$a -ge $Min -and [int]$a -le $Max) { return $a }
        Write-Warn "Please type a number from $Min to $Max."
    }
}
function New-Password {
    $chars = 'abcdefghijklmnopqrstuvwxyz0123456789'
    $bytes = New-Object byte[] 8
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

if (Test-Path -LiteralPath $EnvFile) {
    Write-Step 'Keeping your existing server.env'
} else {
    Write-Step 'Server settings (you can change them later in server.env)'
    $world   = Read-Answer '    World name (an existing save, or a new one to create)' 'Server World'
    $pass    = Read-Answer '    Password friends will type' (New-Password)
    $players = Read-Number '    World made for how many players: 2, 3 or 4 (4 = 4+)' '4' 2 4
    $maxp    = Read-Number '    How many people can be connected at once' $players 1 64
    $port    = Read-Number '    UDP port' '7777' 1 65535

    $out = foreach ($l in ([IO.File]::ReadAllText($EnvExample) -split "\r?\n")) {
        if     ($l -match '^WORLD=')      { 'WORLD="' + $world + '"' }
        elseif ($l -match '^PASSWORD=')   { 'PASSWORD="' + $pass + '"' }
        elseif ($l -match '^PLAYERS=')    { "PLAYERS=$players" }
        elseif ($l -match '^MAXPLAYERS=') { "MAXPLAYERS=$maxp" }
        elseif ($l -match '^PORT=')       { "PORT=$port" }
        else { $l }
    }
    # LF line endings and no BOM, so the same file also works with the Linux scripts.
    Write-TextFile $EnvFile ($out -join "`n")
    Write-Host '    Saved to server.env'
}
$cfg = Get-ServerSettings

# ---------------------------------------------------------------- done
Write-Host ''
Write-Step 'Installed.'
Write-Host '    Start it now:            windows\start-server.bat     (stop: windows\stop-server.bat)'
Write-Host '    Or at every logon:       windows\install.bat -Task'
Write-Host ''
Write-Host '    The FIRST start takes several minutes (BepInEx prepares itself); later ones about a minute.'
Write-Host '    It is ready when the log says SERVER READY:'
Write-Host "        Get-Content `"$($cfg.GAME_DIR)\BepInEx\LogOutput.log`" -Wait -Tail 20"
Write-Host ''
Write-Host "    Allow UDP port $($cfg.PORT) in Windows Firewall:  windows\install.bat -Firewall  (as administrator)"
Write-Host "    and, for friends over the internet, forward UDP $($cfg.PORT) on your router to this PC."
Write-Host ''
Write-Host "    Worlds are kept in $($cfg.SAVE_DIR)"
Write-Host "    Friends join with N2NDirectConnect or KamRah's Direct Connect: this PC's IP, password `"$($cfg.PASSWORD)`"."
