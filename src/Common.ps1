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

# 16 for a Windows 3.x program (MZ, not PE), 32 for a Win32 program, otherwise $null.
function Get-ExeBits([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 64 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) { return $null }
    $pe = [BitConverter]::ToInt32($bytes, 60)
    if ($pe -lt 0 -or $pe + 4 -gt $bytes.Length) { return 16 }
    $sig = [Text.Encoding]::ASCII.GetString($bytes, $pe, 2)
    if ($sig -eq 'PE') {
        $machine = [BitConverter]::ToUInt16($bytes, $pe + 4)
        if ($machine -eq 0x14c) { return 32 }
        return $null
    }
    16
}

function Find-Otvdm {
    $path = Join-Path (Split-Path $PSScriptRoot) 'helpers\winevdm\otvdm.exe'
    if (Test-Path -LiteralPath $path) { $path }
}

# winevdm reads this Windows compatibility entry for the 16-bit program. 256COLOR makes GetDeviceCaps
# report 8-bit colour; 640X480 keeps the picture at the size Magpie can enlarge.
function Set-Win16Compat([string]$Exe) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers')
    $key.SetValue($Exe, '~ 256COLOR 640X480')
    $key.Close()
}

function Remove-Win16Compat([string]$Exe) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers', $true)
    if (-not $key) { return }
    if ($key.GetValue($Exe)) { $key.DeleteValue($Exe, $false) }
    $key.Close()
}

# Some 16-bit games open files by a drive letter, such as D:\MONSTER\IPL.DIR. If that letter is free,
# point it at the mounted disc, or at the game folder when the files were copied there.
function Connect-GameDrives([string]$Exe, [string]$Root) {
    $mapped = @()
    if (-not $Exe -or -not (Test-Path -LiteralPath $Exe) -or -not $Root -or -not (Test-Path -LiteralPath $Root)) { return $mapped }
    $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($Exe))
    $letters = [regex]::Matches($text, '(?<![A-Za-z])([D-Z]):\\') | ForEach-Object { $_.Groups[1].Value.ToUpper() } | Sort-Object -Unique
    foreach ($letter in $letters) {
        if (Test-Path -LiteralPath "${letter}:\") { continue }
        subst "${letter}:" $Root | Out-Null
        if (Test-Path -LiteralPath "${letter}:\") { $mapped += $letter }
    }
    $mapped
}

function Disconnect-GameDrives($Letters) {
    foreach ($letter in @($Letters)) {
        if ($letter) { subst "${letter}:" /D | Out-Null }
    }
}

# Old 16-bit games often refuse to start unless Windows reports 256 colours. winevdm can pretend that.
function Set-OtvdmPalette {
    $ini = Join-Path (Split-Path $PSScriptRoot) 'helpers\winevdm\otvdm.ini'
    if (-not (Test-Path -LiteralPath $ini)) { return }
    $text = [IO.File]::ReadAllText($ini)
    if ($text -match '(?m)^DIBPalette=1\s*$') { return }
    if ($text -match '(?m)^;?DIBPalette=') { $text = [regex]::Replace($text, '(?m)^;?DIBPalette=.*$', 'DIBPalette=1') }
    else { $text = $text.TrimEnd() + "`r`nDIBPalette=1`r`n" }
    [IO.File]::WriteAllText($ini, $text)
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

# Putt-Putt games start with Smooth-AI. Other very small pictures do too.
# A larger picture keeps the usual first look.
function Test-PuttPuttGame([string]$Name, [string]$Project) {
    if ($Project -match '^(?i)PUTT') { return $true }
    if ($Name -match '(?i)putt[\s-]*putt') { return $true }
    $false
}

function Get-SmallPictureLook([int]$Width, [int]$Height, [string]$Name, [string]$Project) {
    if (Test-PuttPuttGame $Name $Project) { return 'SmoothAI' }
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
. (Join-Path $PSScriptRoot 'Motivate.ps1')
