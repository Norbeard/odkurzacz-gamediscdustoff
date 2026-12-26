<#
.SYNOPSIS
  Tells what is on a game disc without installing it: publisher, engine, graphics, and how the game would be run.
  The engine decides which route a game takes. The publisher is only information.
.EXAMPLE
  .\Scan-Disc.ps1 -Iso "D:\game.iso"
#>
param([Parameter(Mandatory)][string]$Iso)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'src\Common.ps1')
$sevenZip = Find-SevenZip
if (-not $sevenZip) { throw '7-Zip is missing. Run Setup-Helpers.ps1 first.' }
$latin = [Text.Encoding]::GetEncoding(28591)

# The disc label is in the first volume descriptor, sector 16.
$label = ''
$stream = [IO.File]::OpenRead($Iso)
try {
    $block = New-Object byte[] 2048
    $stream.Position = 32768
    if ($stream.Read($block, 0, 2048) -eq 2048 -and $latin.GetString($block, 1, 5) -eq 'CD001') { $label = $latin.GetString($block, 40, 32).Trim(" `0".ToCharArray()) }
}
finally { $stream.Close() }

$files = @(); $file = $null
foreach ($line in & $sevenZip l -slt -sccUTF-8 $Iso) {
    if ($line -like 'Path = *') { $file = $line.Substring(7) }
    elseif ($file -and $line -match '^Size = (\d+)') {
        $files += [pscustomobject]@{ Path = $file; Dir = [string](Split-Path $file); Name = (Split-Path $file -Leaf); Size = [long]$Matches[1] }
        $file = $null
    }
}
$result = [ordered]@{ Label = $label; Publisher = $null; Engine = $null; Graphics = $null; Scaler = $null; Folder = ''; Exe = $null; Files = @(); Registry = @() }

$temp = Join-Path ([IO.Path]::GetTempPath()) ('dustoff-' + [guid]::NewGuid().ToString('N'))
try {
    # Only small loose files are needed. The DirectX and Windows updates on old discs are not part of the game.
    & $sevenZip x $Iso "-o$temp" -y -r '*.exe' '*.txt' '*.ini' '*.inf' '-xr!directx*' '-xr!support' | Out-Null
    $programs = @{}
    foreach ($f in $files | Where-Object { $_.Name -like '*.exe' -and $_.Size -lt 30MB }) {
        $path = Join-Path $temp $f.Path
        if (Test-Path -LiteralPath $path) { $programs[$f.Path] = $latin.GetString([IO.File]::ReadAllBytes($path)) }
    }

    # Engine
    $movieDirs = @($files | Where-Object { $_.Name -match '\.(dxr|dir)$' } | Select-Object -ExpandProperty Dir -Unique)
    $projector = $files | Where-Object { $_.Name -like '*.exe' -and $movieDirs -contains $_.Dir } |
        Sort-Object @{ e = { ($_.Dir -split '\\').Count } }, @{ e = 'Size'; Descending = $true } | Select-Object -First 1
    $d3d8 = $files | Where-Object { $programs[$_.Path] -match '(?i)\bd3d8\.dll' } | Sort-Object Size -Descending | Select-Object -First 1
    # AIDEM's older games: loose .ann animations and a DirectDraw program. Other programs may be on the disc too (demos,
    # other versions): the game is the one that the autorun and setup programs name.
    $oldAidem = if ($files | Where-Object { $_.Name -like '*.ann' }) {
        $files | Where-Object { $programs[$_.Path] -match '(?i)\bddraw\.dll' } | Sort-Object -Descending {
            $me = $_; @($programs.Keys | Where-Object { $_ -ne $me.Path -and $programs[$_] -match "(?i)\b$([regex]::Escape($me.Name))" }).Count * 1GB + $me.Size } | Select-Object -First 1
    }
    if ($files | Where-Object { $_.Path -match '^(piklib\d*|bloomoo\w*)\.dll$' }) {
        $result.Engine = 'Piklib'; $result.Graphics = 'DirectDraw'; $result.Scaler = 'cnc-ddraw'   # the EXE is named in INSTALL.INI
    }
    elseif ($projector) {
        # The shallowest folder with both a movie and an EXE; the projector is its biggest EXE.
        $result.Engine = 'Director'; $result.Graphics = 'GDI'; $result.Scaler = 'Magpie'
        $result.Folder = $projector.Dir; $result.Exe = $projector.Name
    }
    elseif ($oldAidem) {
        # AIDEM before Piklib: the program reads nearly everything from the disc. Only the music is opened without a path,
        # from the folder of the game, so the WAV files next to the EXE are installed with it.
        $result.Engine = 'AIDEM (.ann)'; $result.Graphics = 'DirectDraw'; $result.Scaler = 'cnc-ddraw'
        $result.Folder = $oldAidem.Dir; $result.Exe = $oldAidem.Name; $result.Files = @($oldAidem.Path) + @($files | Where-Object { $_.Dir -eq $oldAidem.Dir -and $_.Name -like '*.wav' } | ForEach-Object Path)
    }
    elseif ($he = $files | Where-Object { $engine = $_; -not $engine.Dir -and $engine.Name -like '*.w32' -and ($files | Where-Object { -not $_.Dir -and $_.Name -eq ([IO.Path]::GetFileNameWithoutExtension($engine.Name) + '.he0') }) } | Select-Object -First 1) {
        # Humongous Entertainment: the .EXE is a 16-bit launcher. The game itself is the .W32, drawn with WinG.
        # Later discs of this author use the same layout. The autorun file names the game when several are present.
        $autorun = Join-Path $temp 'AUTORUN.INF'
        if (Test-Path -LiteralPath $autorun) {
            $named = [regex]::Match([IO.File]::ReadAllText($autorun), '(?im)^game\s*=\s*(\S+\.w32)\s*$')
            if ($named.Success) { $he = $files | Where-Object { -not $_.Dir -and $_.Name -eq $named.Groups[1].Value } | Select-Object -First 1 }
        }
        $base = [IO.Path]::GetFileNameWithoutExtension($he.Name)
        $result.Engine = 'HE (WinG)'; $result.Graphics = 'WinG'; $result.Scaler = 'Magpie'
        $result.Exe = "$base.exe"
        $result.Files = @($files | Where-Object { -not $_.Dir -and $_.Name -like "$base.*" -and $_.Name -notlike '*.EXE' } | ForEach-Object Path)
        $result.Files += @($files | Where-Object { $_.Path -match '(?i)^(SYSTEM\\POINTER\.DLL|SYSTEM\\WIN95\\WING32\.DLL|SYSTEM\\WING\\(WING\.DLL|WINGDE\.DLL|WINGDIB\.DRV|WINGPAL\.WND))$' } | ForEach-Object Path)
    }
    elseif ($d3d8) {
        $result.Engine = 'Direct3D 8'; $result.Graphics = 'Direct3D 8'; $result.Scaler = 'dgVoodoo2'
        $result.Folder = $d3d8.Dir; $result.Exe = $d3d8.Name
        # Some games are started by a settings program next to them. It contains the name of the real program.
        $starter = $files | Where-Object { $_.Dir -eq $d3d8.Dir -and $_.Path -ne $d3d8.Path -and $programs[$_.Path] -and $programs[$_.Path].Contains($d3d8.Name) } | Select-Object -First 1
        if ($starter) { $result.Exe = $starter.Name }
    }
    else {
        # Not supported yet, but say what the biggest program uses.
        $biggest = $files | Where-Object { $programs[$_.Path] -match '(?i)\b(d3d9|ddraw|opengl32|glide\w*)\.dll' } | Sort-Object Size -Descending | Select-Object -First 1
        if ($biggest) { $result.Graphics = ([regex]::Match($programs[$biggest.Path], '(?i)\b(d3d9|ddraw|opengl32|glide\w*)\.dll')).Value.ToLower() }
    }

    # Publisher
    $texts = @($label) + @(Get-ChildItem -LiteralPath $temp -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ne '.exe' -and $_.Length -lt 1MB } | ForEach-Object { $latin.GetString([IO.File]::ReadAllBytes($_.FullName)) })
    $all = $texts -join "`n"
    if ($all -match '(?i)aidem') { $result.Publisher = 'AIDEM Media' }
    elseif ($all -match '(?i)humongous') { $result.Publisher = 'Humongous Entertainment' }
    elseif ($all -match '(?i)disney') { $result.Publisher = 'Disney Interactive' }
    elseif ($result.Exe) { $result.Publisher = (Get-Item -LiteralPath (Join-Path (Join-Path $temp $result.Folder) $result.Exe)).VersionInfo.CompanyName }

    # The setup program of Disney lists the registry entries it writes: KEY1=InstallPath,PATH,SOFTWARE\...
    # Only those that hold the folder of the game are needed.
    if ($result.Scaler -eq 'dgVoodoo2') {
        foreach ($ini in $files | Where-Object Name -eq 'install.ini') {
            $path = Join-Path $temp $ini.Path
            if (-not (Test-Path -LiteralPath $path)) { continue }
            foreach ($line in [IO.File]::ReadAllLines($path, $latin)) {
                if ($line -match '^\s*KEY\d+\s*=\s*([^,]+),PATH,SOFTWARE\\([^,]+)') { $result.Registry += [pscustomobject]@{ Key = $Matches[2].Trim(); Value = $Matches[1].Trim() } }
            }
        }
    }
}
finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force } }
[pscustomobject]$result
