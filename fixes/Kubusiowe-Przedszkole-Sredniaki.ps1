<#
.SYNOPSIS
  Fixes three things in the installed copy of Kubusiowe Przedszkole - Sredniaki:
  1. Script error in the kangaroo's kitchen (2AB) when a letter was dropped anywhere but on the board or in the pot.
     The script calls "intersect" (does not exist) instead of "intersects".
  2. Black areas after a change of difficulty. The game fades to black there and draws the new scene meanwhile, which
     modern Windows keeps black. The fade is switched off on those frames only (palette setting 60 -> 00, a value the
     game uses itself on other frames).
  3. Black screen when a house or the map opens: the same fade on the first frame of each scene. The fades of
     the log-in scene, the intros and the cutscenes are left as they are.
  Each changed file is kept as <name>.original. Install-Game.ps1 runs this by itself. -Undo puts the originals back;
  -Check only tells whether this is the game (and version) the fix was made for.
#>
param([Parameter(Mandatory)][string]$GameDir, [switch]$Undo, [switch]$Check)
$ErrorActionPreference = 'Stop'

# Offset = expected bytes > new bytes. A fade is checked together with the bytes before it: cast, palette, speed.
$fixes = @(
    @{ File = '2AB\2AB.dxr'; Size = 123150; Changes = @(
        @(48978, '9701bd', '9701bb'), @(49035, '9701bd', '9701bb'), @(49059, '9701bd', '9701bb'), @(49084, '9701bd', '9701bb'),
        @(103730, '000400011960', '000400011900'), @(97682, '000400011960', '000400011900')) }
    @{ File = '2CE\2CE.dxr'; Size = 90312;  Changes = @(@(83760, '000300011960', '000300011900'), @(80444, '000300011960', '000300011900')) }
    @{ File = '2CP\2CP.dxr'; Size = 166830; Changes = @(
        @(155296, '000500011960', '000500011900'), @(155476, '000500011960', '000500011900'), @(155974, '000500011960', '000500011900'),
        @(149480, '000500011960', '000500011900')) }
    @{ File = '2FT\2FT.dxr'; Size = 70126;  Changes = @(@(62232, '000400011960', '000400011900'), @(58616, '000400011960', '000400011900')) }
    @{ File = '2PD\2PD.dxr'; Size = 218382; Changes = @(@(180774, '000500011960', '000500011900'), @(177758, '000500011960', '000500011900')) }
    @{ File = '2ET\2et.dxr'; Size = 60272;  Changes = @(, @(56838, '0001002a1960', '0001002a1900')) }
    @{ File = '2NV\2NV.dxr'; Size = 77724;  Changes = @(, @(66758, '000400121960', '000400121900')) }
    @{ File = '2PN\2PN.dxr'; Size = 116684; Changes = @(, @(109642, '000500011960', '000500011900')) }
    @{ File = '2PS\2PS.dxr'; Size = 116852; Changes = @(, @(102094, '000500011960', '000500011900')) }
    @{ File = '2TT\2tt.dxr'; Size = 116790; Changes = @(, @(109720, '000100111960', '000100111900')) }
    # Tiger's house also covers the screen with a "Blackout" sprite and then jumps into the fade of the arrival (frame 2).
    # Show the room's background (the same sprite as on frame 1) instead, and switch that fade off too.
    @{ File = '2TP\2TP.dxr'; Size = 89752;  Changes = @(
        @(85022, '000400011960', '000400011900'), @(81534, '000400011960', '000400011900'),
        @(85040, '1080ff000001000d00000405ffa7ffc2029202fc00000200', '1000ff00000400020000040500f0014001e0028000000000')) }
)
function Get-Hex($Bytes, $Offset, $Count) { -join ($Bytes[$Offset..($Offset + $Count - 1)] | ForEach-Object { '{0:x2}' -f $_ }) }

if ($Check) {
    foreach ($fix in $fixes) {
        $f = Get-Item -LiteralPath (Join-Path $GameDir $fix.File) -ErrorAction SilentlyContinue
        if (-not $f -or $f.Length -ne $fix.Size) { return $false }
    }
    return $true
}
if (Get-Process projector -ErrorAction SilentlyContinue) { throw 'Close the game first.' }

if ($Undo) {
    foreach ($fix in $fixes) {
        $file = Join-Path $GameDir $fix.File
        if (Test-Path "$file.original") { Copy-Item "$file.original" $file -Force; "$($fix.File): original restored" }
    }
    return
}

# Check everything first, so that either all files are changed or none.
$todo = foreach ($fix in $fixes) {
    $file = Join-Path $GameDir $fix.File
    $bytes = [IO.File]::ReadAllBytes($file); $count = 0
    if ($bytes.Length -ne $fix.Size) { throw "$($fix.File) is not the version this fix was made for. Nothing was changed." }
    foreach ($change in $fix.Changes) {
        $offset, $old, $new = $change
        $found = Get-Hex $bytes $offset ($old.Length / 2)
        if ($found -eq $new) { continue }
        if ($found -ne $old) { throw "$($fix.File) has $found at $offset, expected $old. Nothing was changed." }
        for ($i = 0; $i -lt $new.Length / 2; $i++) { $bytes[$offset + $i] = [Convert]::ToByte($new.Substring($i * 2, 2), 16) }
        $count++
    }
    @{ Name = $fix.File; File = $file; Bytes = $bytes; Count = $count }
}
foreach ($t in $todo) {
    if (-not $t.Count) { "$($t.Name): already fixed"; continue }
    if (-not (Test-Path "$($t.File).original")) { Copy-Item $t.File "$($t.File).original" }
    [IO.File]::WriteAllBytes($t.File, $t.Bytes)
    "$($t.Name): $($t.Count) change(s)"
}
