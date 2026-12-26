# Shared by the scripts of this tool.

# The looks each helper program offers. The first one is the default.
$looksOf = @{
    'Magpie'    = 'AI', 'SmoothAI', 'Smooth', 'Sharp', 'Soft', 'Original'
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

# A very small picture, 320 by 200 or the same picture shown at double size, starts with Smooth-AI.
# A larger picture keeps the usual first look.
function Get-SmallPictureLook([int]$Width, [int]$Height) {
    if ($Width -gt 0 -and $Height -gt 0 -and $Width -le 640 -and $Height -le 400) { 'SmoothAI' } else { $looksOf['Magpie'][0] }
}

# Live pointer speed, 1 to 20. Magpie lowers it while a game is enlarged.
function Get-PointerSpeed {
    if (-not ('Dustoff.Pointer' -as [type])) {
        Add-Type -Namespace Dustoff -Name Pointer -MemberDefinition @'
[DllImport("user32.dll")] static extern bool SystemParametersInfo(uint action, uint param, ref int value, uint ini);
[DllImport("user32.dll")] static extern bool SystemParametersInfo(uint action, uint param, IntPtr value, uint ini);
public static int Get() { int value = 0; SystemParametersInfo(0x70, 0, ref value, 0); return value; }
public static void Set(int value) { SystemParametersInfo(0x71, 0, (IntPtr)value, 0); }
'@
    }
    [Dustoff.Pointer]::Get()
}

# The pointer speed saved in Windows. The slider is MouseSensitivity; MouseSpeed there is only the precision switch.
function Get-SavedPointerSpeed {
    $saved = 10
    try {
        $value = [int](Get-ItemProperty -LiteralPath 'HKCU:\Control Panel\Mouse' -ErrorAction Stop).MouseSensitivity
        if ($value -ge 1 -and $value -le 20) { $saved = $value }
    } catch { }
    $saved
}

# Puts the live pointer speed back to the speed Windows has saved.
function Restore-PointerSpeed {
    $saved = Get-SavedPointerSpeed
    [void](Get-PointerSpeed)
    if ([Dustoff.Pointer]::Get() -ne $saved) { [Dustoff.Pointer]::Set($saved) }
    $saved
}

# Engine helpers, grouped so a later game of the same kind can reuse them.
. (Join-Path $PSScriptRoot 'He.ps1')
. (Join-Path $PSScriptRoot 'Steam.ps1')
