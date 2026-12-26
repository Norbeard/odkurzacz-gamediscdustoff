# Steam games that stay in their Steam folder.
# Steam libraries on this computer. The game stays in its Steam folder.
function Get-SteamLibraries {
    $roots = @()
    foreach ($key in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        $path = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).SteamPath
        if (-not $path) { $path = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).InstallPath }
        if ($path) { $roots += $path }
    }
    $libraries = @()
    foreach ($root in $roots | Select-Object -Unique) {
        $libraries += $root
        foreach ($file in (Join-Path $root 'steamapps\libraryfolders.vdf'), (Join-Path $root 'config\libraryfolders.vdf')) {
            if (-not (Test-Path -LiteralPath $file)) { continue }
            foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file), '"path"\s+"([^"]+)"')) {
                $libraries += $match.Groups[1].Value.Replace('\\', '\')
            }
        }
    }
    $seen = @{}
    foreach ($library in $libraries) {
        if (-not $library -or -not (Test-Path -LiteralPath $library)) { continue }
        $key = $library.TrimEnd('\').ToLowerInvariant()
        if ($seen[$key]) { continue }
        $seen[$key] = $true
        $library
    }
}

function Read-SteamLooks {
    $file = Join-Path (Split-Path $PSScriptRoot) 'steam.json'
    if (-not (Test-Path -LiteralPath $file)) { return @{} }
    try {
        $saved = [IO.File]::ReadAllText($file) | ConvertFrom-Json
        $looks = @{}
        foreach ($item in $saved.PSObject.Properties) { $looks[$item.Name] = [string]$item.Value }
        return $looks
    } catch { return @{} }
}

function Set-SteamLook([string]$AppId, [string]$Preset) {
    $looks = Read-SteamLooks
    $looks[$AppId] = $Preset
    $file = Join-Path (Split-Path $PSScriptRoot) 'steam.json'
    ($looks | ConvertTo-Json) | Set-Content -LiteralPath $file -Encoding UTF8
}

# The Steam folder this tool looks in. A saved choice wins; otherwise the Steam install found on this computer.
function Get-SteamFolder {
    $settingsFile = Join-Path (Split-Path $PSScriptRoot) 'settings.json'
    if (Test-Path -LiteralPath $settingsFile) {
        try {
            $saved = [IO.File]::ReadAllText($settingsFile) | ConvertFrom-Json
            if ($saved.SteamFolder -and (Test-Path -LiteralPath $saved.SteamFolder)) { return [string]$saved.SteamFolder }
        } catch { }
    }
    @(Get-SteamLibraries) | Select-Object -First 1
}

# Folders to search for Steam games. A Steam install also lists its other library folders.
function Get-SteamSearchRoots([string]$Folder) {
    if (-not $Folder -or -not (Test-Path -LiteralPath $Folder)) { return }
    $roots = @($Folder)
    foreach ($file in (Join-Path $Folder 'steamapps\libraryfolders.vdf'), (Join-Path $Folder 'config\libraryfolders.vdf'), (Join-Path $Folder 'libraryfolders.vdf')) {
        if (-not (Test-Path -LiteralPath $file)) { continue }
        foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file), '"path"\s+"([^"]+)"')) {
            $roots += $match.Groups[1].Value.Replace('\\', '\')
        }
    }
    $seen = @{}
    foreach ($root in $roots) {
        if (-not $root -or -not (Test-Path -LiteralPath $root)) { continue }
        $key = $root.TrimEnd('\').ToLowerInvariant()
        if ($seen[$key]) { continue }
        $seen[$key] = $true
        $root
    }
}

# One Humongous Steam folder: the data files, ScummVM, and a settings file that names the game.
function Read-SteamHeGame([string]$Dir, [string]$Name, [string]$AppId, $Looks) {
    if (-not (Get-ChildItem -LiteralPath $Dir -Filter '*.he0' -File -ErrorAction SilentlyContinue)) { return }
    $exe = Get-ChildItem -LiteralPath $Dir -Filter 'scummvm.exe' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { return }
    $ini = Get-ChildItem -LiteralPath $exe.DirectoryName -Filter '*.ini' -File -ErrorAction SilentlyContinue |
        Where-Object { [IO.File]::ReadAllText($_.FullName) -match '(?im)^\s*gameid\s*=' } | Select-Object -First 1
    if (-not $ini) { return }
    $iniText = [IO.File]::ReadAllText($ini.FullName)
    if ($iniText -notmatch '(?im)^\s*gameid\s*=\s*(\S+)') { return }
    $gameId = $Matches[1]
    $save = Join-Path $Dir 'Saves'
    if ($iniText -match '(?im)^\s*savepath\s*=\s*(.+?)\s*$') {
        $save = $Matches[1].Trim()
        if (-not [IO.Path]::IsPathRooted($save)) { $save = [IO.Path]::GetFullPath((Join-Path $exe.DirectoryName $save)) }
        $save = $save.TrimEnd('\')
    }
    if (-not $AppId) { $AppId = $Dir }
    # These Steam Humongous games draw a very small picture. Smooth-AI is the starting look until a look is chosen.
    $preset = if ($Looks[$AppId] -and $looksOf['Magpie'] -contains $Looks[$AppId]) { $Looks[$AppId] } else { 'SmoothAI' }
    [pscustomobject]@{
        Kind = 'Game'; Name = $Name; Dir = $Dir; Path = $Dir; Steam = $true; AppId = $AppId
        Config = [pscustomobject]@{
            Exe = $exe.FullName.Substring($Dir.TrimEnd('\').Length + 1)
            Scaler = 'Magpie'; Preset = $preset; Engine = 'HE (ScummVM)'; Publisher = 'Humongous Entertainment'
            GameId = $gameId; SavePath = $save; SteamIni = $ini.FullName; AppId = $AppId
        }
    }
}

# Humongous games that Steam installed with ScummVM. The original program is not in those folders.
function Get-SteamHeGames([string]$Folder) {
    if (-not $Folder) { $Folder = Get-SteamFolder }
    $looks = Read-SteamLooks
    $seen = @{}
    foreach ($library in Get-SteamSearchRoots $Folder) {
        $apps = Join-Path $library 'steamapps'
        if (-not (Test-Path -LiteralPath $apps)) { $apps = $library }
        foreach ($manifest in Get-ChildItem -LiteralPath $apps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue) {
            $text = [IO.File]::ReadAllText($manifest.FullName)
            if ($text -notmatch '"appid"\s+"(\d+)"' ) { continue }
            $appId = $Matches[1]
            if ($seen[$appId]) { continue }
            if ($text -notmatch '"name"\s+"([^"]+)"') { continue }
            $name = $Matches[1]
            if ($text -notmatch '"installdir"\s+"([^"]+)"') { continue }
            $dir = Join-Path (Join-Path $apps 'common') $Matches[1]
            if (-not (Test-Path -LiteralPath $dir)) { continue }
            $game = Read-SteamHeGame $dir $name $appId $looks
            if (-not $game) { continue }
            $seen[$appId] = $true
            $seen[$dir.TrimEnd('\').ToLowerInvariant()] = $true
            $game
        }
        $common = Join-Path $apps 'common'
        if (-not (Test-Path -LiteralPath $common)) { $common = $library }
        if (-not (Test-Path -LiteralPath $common)) { continue }
        foreach ($dir in Get-ChildItem -LiteralPath $common -Directory -ErrorAction SilentlyContinue) {
            $key = $dir.FullName.TrimEnd('\').ToLowerInvariant()
            if ($seen[$key]) { continue }
            $game = Read-SteamHeGame $dir.FullName $dir.Name '' $looks
            if (-not $game) { continue }
            $seen[$key] = $true
            $game
        }
    }
}

# A game this tool installed, or a Steam Humongous game. The two lists stay separate, even when the names match.
function Find-LaunchGame([string]$Name, [switch]$Steam) {
    if ($Steam) { return Get-SteamHeGames | Where-Object { $_.Name -eq $Name } | Select-Object -First 1 }
    $dir = Join-Path (Split-Path (Split-Path $PSScriptRoot)) $Name
    $cfgPath = Join-Path $dir 'game.json'
    if (-not (Test-Path -LiteralPath $cfgPath)) { return }
    $cfg = [IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json
    [pscustomobject]@{ Dir = $dir; Config = $cfg; Steam = $false }
}

# ScummVM reads relative paths from its own settings file. A separate file keeps the Steam settings untouched.
function Write-SteamScummConfig($Game, [string]$ConfigPath) {
    $ini = [IO.File]::ReadAllText($Game.Config.SteamIni)
    $theme = Split-Path $Game.Config.SteamIni
    $lines = @(
        '[scummvm]'
        'fullscreen=false'
        'gfx_mode=1x'
        'filtering=false'
        'aspect_ratio=false'
        'themepath=.\'
    )
    # ScummVM splits a settings value on spaces. Relative paths from its own folder avoid the spaces in the Steam path.
    $from = (Split-Path $Game.Config.SteamIni).TrimEnd('\') + '\'
    $save = $Game.Config.SavePath.TrimEnd('\') + '\'
    $relSave = if ($save.StartsWith($from, 'OrdinalIgnoreCase')) { $save.Substring($from.Length) } else { '..\Saves\' }
    $section = @(
        "[$($Game.Config.GameId)]"
        "gameid=$($Game.Config.GameId)"
        'path=..\'
        "savepath=$relSave"
    )
    # This Steam ScummVM opens its own menu instead of the game when updates_check is missing.
    foreach ($key in 'description', 'language', 'platform', 'subtitles', 'music_driver', 'opl_driver', 'speech_volume', 'sfx_volume', 'music_volume', 'talkspeed', 'updates_check', 'guioptions') {
        if ($ini -match "(?im)^\s*$key\s*=\s*(.+?)\s*$") { $section += "$key=$($Matches[1].Trim())" }
    }
    $text = ($lines + '' + $section) -join "`r`n"
    [IO.File]::WriteAllText($ConfigPath, $text + "`r`n")
}
