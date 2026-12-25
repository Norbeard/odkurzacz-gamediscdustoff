# Shared by the scripts of this tool.

# The looks each helper program offers. The first one is the default.
$looksOf = @{
    'Magpie'    = 'AI', 'Smooth', 'Sharp', 'Soft', 'Original'
    'cnc-ddraw' = 'Smooth', 'Sharp', 'Soft', 'Original', 'AI'   # AI: cnc-ddraw makes a small window, Magpie enlarges it
    'dgVoodoo2' = 'HD', 'Original'
}

function Find-SevenZip {
    $places = "$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe", (Get-Command 7z.exe -ErrorAction SilentlyContinue).Source
    $places | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}

# Shaders of cnc-ddraw for each look.
$shaders = @{
    Smooth   = 'Shaders\xbrz\xbrz-freescale-multipass.glsl'
    Sharp    = 'Shaders\interpolation\fsr.glsl'
    Soft     = 'Shaders\interpolation\catmull-rom-bilinear.glsl'
    Original = 'Shaders\nearest-neighbor.glsl'
    AI       = 'Shaders\nearest-neighbor.glsl'   # nothing to do: the window has the size of the game's picture
}

# Old games cannot handle letters like the Polish ones in a folder name.
function Get-PlainName([string]$Text) {
    $Text = $Text.Replace([string][char]0x142, 'l').Replace([string][char]0x141, 'L').Normalize([Text.NormalizationForm]::FormD)
    ($Text -replace '\p{Mn}', '' -replace '[^\x20-\x7e]|[<>:"/\\|?*]', ' ' -replace '\s+', ' ').Trim(' .'.ToCharArray())
}

# The helper program of a game. Early versions did not write cnc-ddraw into game.json.
function Get-GameScaler($Config) { if ($Config.Scaler) { $Config.Scaler } else { 'cnc-ddraw' } }

# The look a game uses now. Early versions did not write it into game.json.
function Get-GamePreset($Config, [string]$GameDir) {
    if ($Config.Preset) { return $Config.Preset }
    $ini = Join-Path $GameDir 'ddraw.ini'
    if ((Test-Path -LiteralPath $ini) -and [IO.File]::ReadAllText($ini) -match '(?m)^shader=([^\r\n]*)') {
        foreach ($look in 'Smooth', 'Sharp', 'Soft', 'Original') { if ($shaders[$look] -eq $Matches[1].Trim()) { return $look } }
    }
    'Smooth'
}
