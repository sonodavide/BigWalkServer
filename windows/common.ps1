# Shared helpers for the Windows scripts. Dot-source it:  . (Join-Path $PSScriptRoot 'common.ps1')
# Windows PowerShell 5.1 compatible. Keep this file ASCII only (5.1 reads BOM-less scripts as ANSI).

$Root       = Split-Path -Parent $PSScriptRoot          # the repository folder
$EnvFile    = Join-Path $Root 'server.env'              # same file and format as on Linux
$EnvExample = Join-Path $Root 'server.env.example'
$PluginDll  = Join-Path $Root 'plugin\BigWalkServer.dll'
$TaskName   = 'Big Walk Server'
$AppId      = '1478500'
# BepInEx 6 be.755 from Thunderstore: the build the plugin is made for (same as install.sh).
$BepInExUrlDefault = 'https://thunderstore.io/package/download/BepInEx/BepInExPack_IL2CPP/6.0.755/'

function Write-Step([string]$Text) { Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Warn([string]$Text) { Write-Host "!!  $Text" -ForegroundColor Yellow }
function Stop-Script([string]$Text) {
    Write-Host "xx  $Text" -ForegroundColor Red
    exit 1
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Reads a bash-style KEY=value file (KEY="value", KEY='value' or KEY=value, # comments) into a hashtable.
function Read-EnvFile([string]$Path) {
    $h = @{}
    if (-not (Test-Path -LiteralPath $Path)) { return $h }
    foreach ($raw in [IO.File]::ReadAllLines($Path)) {      # UTF-8, BOM or not
        $line = $raw.Trim()
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        if ($line -notmatch '^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { continue }
        $key = $Matches[1]
        $rest = $Matches[2]
        $q = ''
        if ($rest.StartsWith('"')) { $q = '"' } elseif ($rest.StartsWith("'")) { $q = "'" }
        if ($q -ne '') {
            $end = $rest.IndexOf($q, 1)
            if ($end -lt 0) { $val = $rest.Substring(1) } else { $val = $rest.Substring(1, $end - 1) }
        } else {
            $val = ($rest -split '\s', 2)[0]                  # unquoted: up to the first space (then a comment)
        }
        $h[$key] = $val
    }
    return $h
}

# Absolute Windows path; relative paths are taken from the repository folder. %VARS% are expanded.
function Resolve-RepoPath([string]$Path) {
    $p = [Environment]::ExpandEnvironmentVariables($Path)
    if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $Root $p }
    return [IO.Path]::GetFullPath($p)
}

# Settings: server.env first, then environment variables, then defaults (like start-server.sh).
function Get-ServerSettings {
    $file = Read-EnvFile $EnvFile
    $defaults = [ordered]@{
        WORLD          = 'Server World'
        PASSWORD       = ''
        PLAYERS        = '4'
        MAXPLAYERS     = ''              # default: PLAYERS
        PORT           = '7777'
        TICKRATE       = '60'
        IDLEFPS        = '5'
        SAVE_DIR       = 'saves'
        GAME_DIR       = 'game'
        BEPINEX_URL    = $BepInExUrlDefault
        BEPINEX_SUBDIR = 'BepInExPack'   # folder inside the zip that holds winhttp.dll
    }
    $s = @{}
    foreach ($k in $defaults.Keys) {
        if ($file.ContainsKey($k)) { $v = $file[$k] } else { $v = [Environment]::GetEnvironmentVariable($k) }
        if ([string]::IsNullOrEmpty($v)) { $v = $defaults[$k] }
        $s[$k] = $v
    }
    if ($s.MAXPLAYERS -eq '') { $s.MAXPLAYERS = $s.PLAYERS }
    foreach ($k in 'PLAYERS', 'MAXPLAYERS', 'PORT', 'TICKRATE', 'IDLEFPS') {
        if ($s[$k] -notmatch '^\d+$') { Stop-Script "$k in server.env must be a whole number (it is '$($s[$k])')." }
    }
    $s.GAME_DIR = Resolve-RepoPath $s.GAME_DIR
    $s.SAVE_DIR = Resolve-RepoPath $s.SAVE_DIR
    return $s
}

function Write-TextFile([string]$Path, [string]$Text) {
    # UTF-8 without BOM: bash on Linux must still be able to source server.env.
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding $false))
}

# Copies the contents of one folder into another, merging with what is already there.
function Copy-Tree([string]$From, [string]$To) {
    $src = [IO.Path]::GetFullPath($From).TrimEnd('\')
    foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File -Force) {
        $dest = Join-Path $To $f.FullName.Substring($src.Length + 1)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        [IO.File]::Copy($f.FullName, $dest, $true)
    }
}

# Keeps the installed plugin in step with the one in this repository (after a git pull, for example).
function Install-Plugin([string]$GameDir) {
    if (-not (Test-Path -LiteralPath $PluginDll)) { return $false }
    $dir = Join-Path $GameDir 'BepInEx\plugins\BigWalkServer'
    [void][IO.Directory]::CreateDirectory($dir)
    [IO.File]::Copy($PluginDll, (Join-Path $dir 'BigWalkServer.dll'), $true)
    return $true
}

# On Windows BepInEx would open its own console window: closing it kills the server without saving,
# and it would show up even when the server runs hidden. start-server.ps1 shows the log instead.
function Disable-BepInExConsole([string]$GameDir) {
    $path = Join-Path $GameDir 'BepInEx\config\BepInEx.cfg'
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $path) { $lines.AddRange([IO.File]::ReadAllLines($path)) }
    $section = ''; $header = -1; $found = $false; $changed = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = $lines[$i].Trim()
        if ($t -match '^\[(.+)\]$') {
            $section = $Matches[1]
            if ($section -eq 'Logging.Console') { $header = $i }
            continue
        }
        if ($section -eq 'Logging.Console' -and $t -match '^Enabled\s*=\s*(.*)$') {
            $found = $true
            if ($Matches[1].Trim() -ne 'false') { $lines[$i] = 'Enabled = false'; $changed = $true }
        }
    }
    if (-not $found) {
        if ($header -ge 0) { $lines.Insert($header + 1, 'Enabled = false') }
        else { $lines.Add(''); $lines.Add('[Logging.Console]'); $lines.Add('Enabled = false') }
        $changed = $true
    }
    if ($changed) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        Write-TextFile $path ((($lines.ToArray()) -join "`r`n") + "`r`n")
    }
}

# Big Walk processes started from this game folder (not the normal Steam install).
function Get-ServerProcess([string]$GameDir) {
    $exe = [IO.Path]::GetFullPath((Join-Path $GameDir 'Big Walk.exe'))
    Get-Process -Name 'Big Walk' -ErrorAction SilentlyContinue | Where-Object {
        $path = $null
        try { $path = $_.Path } catch { }
        $path -and ([IO.Path]::GetFullPath($path) -ieq $exe)
    }
}

# Asks the plugin to save the world and quit.
function Request-ServerStop([string]$GameDir) {
    $dir = Join-Path $GameDir 'BepInEx\BigWalkServer'
    [void][IO.Directory]::CreateDirectory($dir)
    [IO.File]::WriteAllText((Join-Path $dir 'stop'), '')
}

# Joins arguments into one command line, quoted the way Windows programs split it again
# (Start-Process in PowerShell 5.1 does not quote array arguments that contain spaces).
function ConvertTo-ArgString([string[]]$Arguments) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($a in $Arguments) {
        if ($a.Length -gt 0 -and $a -notmatch '[\s"]') { $out.Add($a); continue }
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append('"')
        $bs = 0
        foreach ($c in $a.ToCharArray()) {
            if ($c -eq [char]'\') { $bs++; continue }
            if ($c -eq [char]'"') { [void]$sb.Append([char]'\', 2 * $bs + 1) }
            elseif ($bs -gt 0) { [void]$sb.Append([char]'\', $bs) }
            [void]$sb.Append($c)
            $bs = 0
        }
        if ($bs -gt 0) { [void]$sb.Append([char]'\', 2 * $bs) }   # backslashes before the closing quote
        [void]$sb.Append('"')
        $out.Add($sb.ToString())
    }
    return ($out.ToArray() -join ' ')
}
