<#
.SYNOPSIS
  Reads what an old 32-bit game program needs, without running it: graphics and other DLLs, how it uses the disc,
  the registry and the screen, and the texts that give away paths and settings.
  Use it when Scan-Disc.ps1 does not know a game, or when a game does not start.
.PARAMETER Find
  Texts to look up in the code. For each place that uses one, its address and the machine code around it are shown.
.EXAMPLE
  .\Inspect-Exe.ps1 -Path "C:\Games\Some game\GAME.EXE"
.EXAMPLE
  .\Inspect-Exe.ps1 -Path "C:\Games\Some game\GAME.EXE" -Find 'InstallPath', 'Install.exe'
.NOTES
  Registry root HKLM: the game expects an entry its setup program wrote. A program without a manifest also sees entries
  under HKCU\Software\Classes\VirtualStore\MACHINE\SOFTWARE\WOW6432Node, see Set-GameRegistry in Install-Game.ps1.
#>
param([Parameter(Mandatory)][string]$Path, [string[]]$Find = @())
$ErrorActionPreference = 'Stop'
$latin = [Text.Encoding]::GetEncoding(28591)
$bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).ProviderPath)
$text = $latin.GetString($bytes)
$pe = if ($bytes.Length -gt 64) { [BitConverter]::ToInt32($bytes, 60) } else { -1 }
if ($pe -lt 0 -or $pe + 56 -gt $bytes.Length -or $text.Substring($pe, 2) -ne 'PE') { throw 'This is not a Windows program (it may be for DOS or 16-bit Windows).' }
if ([BitConverter]::ToUInt16($bytes, $pe + 4) -ne 0x14c) { throw 'This is not a 32-bit x86 program.' }

$base = [BitConverter]::ToUInt32($bytes, $pe + 52)
$first = $pe + 24 + [BitConverter]::ToUInt16($bytes, $pe + 20)
$sections = for ($i = 0; $i -lt [BitConverter]::ToUInt16($bytes, $pe + 6); $i++) {
    $s = $first + 40 * $i
    [pscustomobject]@{ Address = [BitConverter]::ToUInt32($bytes, $s + 12); Size = [BitConverter]::ToUInt32($bytes, $s + 16); Offset = [BitConverter]::ToUInt32($bytes, $s + 20) }
}
function Get-Address([long]$Offset) {
    foreach ($s in $sections) { if ($Offset -ge $s.Offset -and $Offset -lt $s.Offset + $s.Size) { return $base + $s.Address + $Offset - $s.Offset } }
}
function Get-Places([string]$What) {
    $p = 0
    while (($p = $text.IndexOf($What, $p, [StringComparison]::Ordinal)) -ge 0) { $p; $p += $What.Length }
}
function Get-Words([string]$Pattern) { @([regex]::Matches($text, $Pattern) | ForEach-Object { $_.Value.Trim() } | Sort-Object -Unique) }

$roots = foreach ($root in @(1, 'HKCU'), @(2, 'HKLM')) {
    # push 8000000x: the registry root given to a registry function
    $count = @(Get-Places ('h' + [char]$root[0] + "`0`0" + [char]0x80)).Count
    if ($count) { "$($root[1]) ($count)" }
}
[pscustomobject]@{
    Program   = Split-Path $Path -Leaf
    Manifest  = $text.Contains('requestedExecutionLevel')
    Dlls      = (Get-Words '(?i)\b[a-z0-9_]{3,20}\.dll\b') -join ', '
    Graphics  = (Get-Words '(Direct3DCreate|DirectDrawCreate|ChangeDisplaySettings|SetDisplayMode|wglCreateContext|glide|gr(Glide|Sst)Init)\w*') -join ', '
    Disc      = (Get-Words '(GetDriveType|GetVolumeInformation|GetLogicalDrive|mciSend)\w*') -join ', '
    Registry  = (Get-Words 'Reg(Open|Create|Query|Set)[A-Z]\w+') -join ', '
    Roots     = $roots -join ', '
    Starts    = (Get-Words '(CreateProcess|ShellExecute|WinExec)\w*') -join ', '
} | Format-List | Out-String -Width 200 | ForEach-Object Trim

''
'Texts with paths, files or settings:'
Get-Words '(?i)[\x20-\x7e]{0,60}(software\\|\.(exe|ini|cfg|avi|mpg|smk|bik|sav)\b|cd-?rom|installpath|directx)[\x20-\x7e]{0,60}' | ForEach-Object { "  $_" }

foreach ($word in $Find) {
    ''
    $used = 0
    foreach ($place in Get-Places ($word + "`0")) {
        $address = Get-Address $place
        if (-not $address) { continue }
        foreach ($p in Get-Places ($latin.GetString([BitConverter]::GetBytes([uint32]$address)))) {
            $used++
            $from = [Math]::Max(0, $p - 60); $to = [Math]::Min($bytes.Length - 1, $p + 100)
            "'$word' is used at $('{0:x}' -f (Get-Address $p)): $(($bytes[$from..$to] | ForEach-Object { '{0:x2}' -f $_ }) -join ' ')"
        }
    }
    if (-not $used) { "'$word' is not used directly." }
}
