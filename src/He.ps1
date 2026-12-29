# Humongous Entertainment games drawn with WinG.
# WinG 1.0 refuses to start unless WING32.DLL sits in the Windows system folder. The check is one jump in that DLL.
# The original stays on the disc. Only the copy in the game folder is changed, so the Windows folder is left alone.
function Repair-WinG32([string]$GameDir) {
    $path = Join-Path $GameDir 'WING32.DLL'
    if (-not (Test-Path -LiteralPath $path)) { throw 'WING32.DLL is missing from the game folder.' }
    $bytes = [IO.File]::ReadAllBytes($path)
    $mark = [Text.Encoding]::ASCII.GetString($bytes)
    if ($bytes.Length -ne 12800 -or -not $mark.Contains('incorrectly installed')) { throw 'This WING32.DLL is not the WinG 1.0 file this fix knows.' }
    # or eax,eax / jnz error / mov esi,1. The jump is taken when the folder is not the system folder.
    if ($bytes[0xA53] -ne 0x0B -or $bytes[0xA54] -ne 0xC0 -or $bytes[0xA57] -ne 0xBE) { throw 'WING32.DLL does not have the expected folder check.' }
    if ($bytes[0xA55] -eq 0x90 -and $bytes[0xA56] -eq 0x90) { return }
    if ($bytes[0xA55] -ne 0x75 -or $bytes[0xA56] -ne 0x11) { throw 'WING32.DLL folder check is not the one this fix changes.' }
    $bytes[0xA55] = 0x90
    $bytes[0xA56] = 0x90
    [IO.File]::WriteAllBytes($path, $bytes)
}

# Early games keep the engine in the .W32, copied over the launcher name. Later games load a .A32 next to it.
function Get-HeEnginePath([string]$GameDir, [string]$Exe) {
    $later = Get-ChildItem -LiteralPath $GameDir -Filter *.a32 -File | Select-Object -First 1
    if ($later) { return $later.FullName }
    Join-Path $GameDir $Exe
}

# This screen reports no palette. The game then reads the system colours from a negative start and clears
# bytes in front of its palette buffer. The damaged mark is noticed only when the game frees that buffer on exit.
# Skipping the read when the palette size is zero leaves the game's own colours and lets the exit finish.
function Repair-HePalette([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) { throw "The game program was not found: $Exe" }
    $bytes = [IO.File]::ReadAllBytes($Exe)
    $before = [byte[]](0x81, 0x7C, 0x24, 0x20, 0x00, 0x01, 0x00, 0x00, 0x0F, 0x8F, 0x14, 0x01, 0x00, 0x00)
    $after = [byte[]](0x83, 0x7C, 0x24, 0x20, 0x00, 0x0F, 0x8E, 0x17, 0x01, 0x00, 0x00, 0x90, 0x90, 0x90)
    $found = -1
    $already = -1
    for ($i = 0; $i -le $bytes.Length - $before.Length; $i++) {
        $sameBefore = $true; $sameAfter = $true
        for ($k = 0; $k -lt $before.Length; $k++) {
            if ($bytes[$i + $k] -ne $before[$k]) { $sameBefore = $false }
            if ($bytes[$i + $k] -ne $after[$k]) { $sameAfter = $false }
        }
        if ($sameBefore) { if ($found -ge 0) { throw 'The palette check was found more than once in the game program.' }; $found = $i }
        if ($sameAfter) { $already = $i }
    }
    if ($found -lt 0) {
        if ($already -ge 0) { return }
        # Later engines already skip the system palette when the screen reports a size of zero.
        if (Test-HeLaterEngine $bytes) { return }
        throw 'This game program does not have the palette check this fix knows.'
    }
    for ($k = 0; $k -lt $after.Length; $k++) { $bytes[$found + $k] = $after[$k] }
    [IO.File]::WriteAllBytes($Exe, $bytes)
}

# The game asks Windows for the screen size, opens a window that large, and draws its picture in the middle.
# Magpie will not enlarge a window that already covers the screen. Report the picture size as the screen size,
# so the window is only as big as the picture. The original program on the disc is left unchanged.
function Repair-HeWindow([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) { throw "The game program was not found: $Exe" }
    $bytes = [IO.File]::ReadAllBytes($Exe)
    if ($bytes.Length -lt 0x40 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) { throw 'This game program is not a Windows program.' }
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    $sectionCount = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $optionalSize = [BitConverter]::ToUInt16($bytes, $pe + 20)
    $optional = $pe + 24
    if ([BitConverter]::ToUInt16($bytes, $optional) -ne 0x10B) { throw 'This game program is not a 32-bit Windows program.' }
    $sectionTable = $optional + $optionalSize
    $sections = @()
    for ($i = 0; $i -lt $sectionCount; $i++) {
        $at = $sectionTable + $i * 40
        $name = [Text.Encoding]::ASCII.GetString($bytes, $at, 8).Trim([char]0)
        $sections += [pscustomobject]@{
            Name = $name
            VirtualSize = [BitConverter]::ToUInt32($bytes, $at + 8)
            VirtualAddress = [BitConverter]::ToUInt32($bytes, $at + 12)
            RawSize = [BitConverter]::ToUInt32($bytes, $at + 16)
            Raw = [BitConverter]::ToUInt32($bytes, $at + 20)
        }
    }
    $hook = $sections | Where-Object Name -eq '.hefix'
    if ($hook) {
        if (Test-HeLaterEngine $bytes) { Repair-HeLaterMetricsSites $Exe $bytes $optional $sections $hook }
        return
    }
    if (Test-HeLaterEngine $bytes) {
        Repair-HeLaterWindow $Exe $bytes $pe $optional $sections $sectionTable $sectionCount
        return
    }
    $thunk = Find-HeMetricsThunk $bytes $optional $sections
    if ([BitConverter]::ToUInt16($bytes, $optional + 70) -band 0x40) { throw 'This game program moves itself in memory, and the window fix cannot follow that.' }
    if ($bytes[$thunk] -ne 0xFF -or $bytes[$thunk + 1] -ne 0x25) { throw 'The screen-size call in the game program is not the one this fix changes.' }

    $size = Find-HePictureSize $bytes
    $width = $size.Width
    $height = $size.Height
    $iat = [BitConverter]::ToUInt32($bytes, $thunk + 2)

    $fileAlign = [BitConverter]::ToUInt32($bytes, $optional + 36)
    $sectionAlign = [BitConverter]::ToUInt32($bytes, $optional + 32)
    $sizeOfHeaders = [BitConverter]::ToUInt32($bytes, $optional + 60)
    $headerAt = $sectionTable + $sectionCount * 40
    if ($headerAt + 40 -gt $sizeOfHeaders) { throw 'The game program has no room for the window fix.' }

    $stub = [byte[]](
        0x8B, 0x44, 0x24, 0x04,
        0x83, 0xF8, 0x00,
        0x75, 0x08,
        0xB8, 0, 0, 0, 0,
        0xC2, 0x04, 0x00,
        0x83, 0xF8, 0x01,
        0x75, 0x08,
        0xB8, 0, 0, 0, 0,
        0xC2, 0x04, 0x00,
        0xFF, 0x25, 0, 0, 0, 0
    )
    [BitConverter]::GetBytes([uint32]$width).CopyTo($stub, 10)
    [BitConverter]::GetBytes([uint32]$height).CopyTo($stub, 23)
    [BitConverter]::GetBytes([uint32]$iat).CopyTo($stub, 32)

    $raw = [uint32]([Math]::Ceiling($bytes.Length / $fileAlign) * $fileAlign)
    $rawSize = [uint32]([Math]::Ceiling($stub.Length / $fileAlign) * $fileAlign)
    $virtualAddress = [uint32]([Math]::Ceiling([BitConverter]::ToUInt32($bytes, $optional + 56) / $sectionAlign) * $sectionAlign)
    $imageBase = [BitConverter]::ToUInt32($bytes, $optional + 28)
    $thunkRva = Get-HeRva $sections $thunk
    $thunkVa = $imageBase + $thunkRva
    $stubVa = $imageBase + $virtualAddress
    $rel = [int]($stubVa - ($thunkVa + 5))

    $out = New-Object byte[] ($raw + $rawSize)
    [Array]::Copy($bytes, $out, $bytes.Length)
    [Array]::Copy($stub, 0, $out, $raw, $stub.Length)

    $nameBytes = [Text.Encoding]::ASCII.GetBytes('.hefix')
    [Array]::Clear($out, $headerAt, 40)
    [Array]::Copy($nameBytes, 0, $out, $headerAt, $nameBytes.Length)
    [BitConverter]::GetBytes([uint32]$stub.Length).CopyTo($out, $headerAt + 8)
    [BitConverter]::GetBytes([uint32]$virtualAddress).CopyTo($out, $headerAt + 12)
    [BitConverter]::GetBytes([uint32]$rawSize).CopyTo($out, $headerAt + 16)
    [BitConverter]::GetBytes([uint32]$raw).CopyTo($out, $headerAt + 20)
    [BitConverter]::GetBytes([uint32]0x60000020).CopyTo($out, $headerAt + 36)
    [BitConverter]::GetBytes([uint16]($sectionCount + 1)).CopyTo($out, $pe + 6)
    [BitConverter]::GetBytes([uint32]($virtualAddress + $sectionAlign)).CopyTo($out, $optional + 56)

    $out[$thunk] = 0xE9
    [BitConverter]::GetBytes([int]$rel).CopyTo($out, $thunk + 1)
    $out[$thunk + 5] = 0x90
    [IO.File]::WriteAllBytes($Exe, $out)
}

# On a 256-colour screen, changing the palette recolours the picture already on the screen.
# This screen has no palette, so those pixels stay as they were drawn. The game redraws only when
# Windows reports that the palette changed, and here that report is zero. A planet description then
# leaves dark patches, and a constellation picture stays faint until its animation draws it again.
# After each palette change the picture is drawn again from the game's own buffer.
function Repair-HeRefresh([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) { throw "The game program was not found: $Exe" }
    $bytes = [IO.File]::ReadAllBytes($Exe)
    if ($bytes.Length -lt 0x40 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) { throw 'This game program is not a Windows program.' }
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    $sectionCount = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $optionalSize = [BitConverter]::ToUInt16($bytes, $pe + 20)
    $optional = $pe + 24
    if ([BitConverter]::ToUInt16($bytes, $optional) -ne 0x10B) { throw 'This game program is not a 32-bit Windows program.' }
    $sectionTable = $optional + $optionalSize
    $sections = @()
    $hookAt = -1
    for ($i = 0; $i -lt $sectionCount; $i++) {
        $at = $sectionTable + $i * 40
        $name = [Text.Encoding]::ASCII.GetString($bytes, $at, 8).Trim([char]0)
        $sections += [pscustomobject]@{
            Name = $name
            VirtualSize = [BitConverter]::ToUInt32($bytes, $at + 8)
            VirtualAddress = [BitConverter]::ToUInt32($bytes, $at + 12)
            RawSize = [BitConverter]::ToUInt32($bytes, $at + 16)
            Raw = [BitConverter]::ToUInt32($bytes, $at + 20)
        }
        if ($name -eq '.hefix') { $hookAt = $at }
    }
    if ($hookAt -lt 0) { throw 'The window fix has to be in the game program before the picture can be drawn again after a palette change.' }
    $hook = $sections | Where-Object Name -eq '.hefix'

    $callAt = -1
    for ($i = 0; $i -le $bytes.Length - 16; $i++) {
        if ($bytes[$i] -ne 0x6A -or $bytes[$i + 1] -ne 0x00 -or $bytes[$i + 2] -ne 0xE8) { continue }
        if ($bytes[$i + 7] -ne 0x5D -or $bytes[$i + 8] -ne 0x5F -or $bytes[$i + 9] -ne 0x5E -or $bytes[$i + 10] -ne 0x5B) { continue }
        if ($bytes[$i + 11] -ne 0x83 -or $bytes[$i + 12] -ne 0xC4 -or $bytes[$i + 13] -ne 0x14 -or $bytes[$i + 14] -ne 0xC2 -or $bytes[$i + 15] -ne 0x10) { continue }
        if ($callAt -ge 0) { throw 'The palette change was found more than once in the game program.' }
        $callAt = $i + 2
    }
    if ($callAt -lt 0) {
        # Later engines already redraw after a palette change when RealizePalette reports a change.
        if (Test-HeLaterEngine $bytes) { return }
        throw 'This game program does not have the palette change this fix knows.'
    }

    $imageBase = [BitConverter]::ToUInt32($bytes, $optional + 28)
    $callRva = Get-HeRva $sections $callAt
    $target = $imageBase + $callRva + 5 + [BitConverter]::ToInt32($bytes, $callAt + 1)
    $targetOff = Convert-HeOffset $sections ([uint32]($target - $imageBase))
    $stubVa = $imageBase + $hook.VirtualAddress + 36
    if ($bytes[$targetOff] -eq 0xE9) {
        $dest = $target + 5 + [BitConverter]::ToInt32($bytes, $targetOff + 1)
        if ($dest -ne $stubVa) { throw 'The palette redraw in the game program is incomplete.' }
        return
    }
    if ($bytes[$targetOff] -ne 0xC2 -or $bytes[$targetOff + 1] -ne 0x04 -or $bytes[$targetOff + 2] -ne 0x00) {
        throw 'The palette change in the game program does not end in the empty refresh this fix replaces.'
    }

    $hwnd = 0
    $getDc = Find-HeImportThunk $bytes $optional $sections 'USER32.dll' 'GetDC'
    for ($i = 0; $i -le $bytes.Length - 11; $i++) {
        if ($bytes[$i] -ne 0xA1 -or $bytes[$i + 5] -ne 0x50 -or $bytes[$i + 6] -ne 0xE8) { continue }
        $from = $imageBase + (Get-HeRva $sections ($i + 6))
        $dest = $from + 5 + [BitConverter]::ToInt32($bytes, $i + 7)
        if ($dest -ne $getDc) { continue }
        $found = [BitConverter]::ToUInt32($bytes, $i + 1)
        if ($hwnd -ne 0 -and $hwnd -ne $found) { throw 'The game window was found at more than one place in the game program.' }
        $hwnd = $found
    }
    if ($hwnd -eq 0) { throw 'The game window was not found in the game program.' }

    $invalidate = Find-HeImportSlot $bytes $optional $sections 'USER32.dll' 'InvalidateRect'
    $update = Find-HeImportSlot $bytes $optional $sections 'USER32.dll' 'UpdateWindow'
    $stub = New-Object byte[] 35
    $stub[0] = 0xA1
    [BitConverter]::GetBytes([uint32]$hwnd).CopyTo($stub, 1)
    $stub[5] = 0x85; $stub[6] = 0xC0
    $stub[7] = 0x74; $stub[8] = 0x17
    $stub[9] = 0x6A; $stub[10] = 0x00
    $stub[11] = 0x6A; $stub[12] = 0x00
    $stub[13] = 0x50
    $stub[14] = 0xFF; $stub[15] = 0x15
    [BitConverter]::GetBytes([uint32]$invalidate).CopyTo($stub, 16)
    $stub[20] = 0xA1
    [BitConverter]::GetBytes([uint32]$hwnd).CopyTo($stub, 21)
    $stub[25] = 0x50
    $stub[26] = 0xFF; $stub[27] = 0x15
    [BitConverter]::GetBytes([uint32]$update).CopyTo($stub, 28)
    $stub[32] = 0xC2; $stub[33] = 0x04; $stub[34] = 0x00

    $rawAt = [int]$hook.Raw + 36
    if ($hook.RawSize -lt 36 + $stub.Length) { throw 'The game program has no room for the palette redraw.' }
    for ($i = 0; $i -lt $stub.Length; $i++) {
        if ($bytes[$rawAt + $i] -ne 0) { throw 'The palette redraw does not fit in the game program.' }
    }
    [Array]::Copy($stub, 0, $bytes, $rawAt, $stub.Length)
    $virtualSize = [Math]::Max([int]$hook.VirtualSize, 36 + $stub.Length)
    [BitConverter]::GetBytes([uint32]$virtualSize).CopyTo($bytes, $hookAt + 8)

    $rel = [int]($stubVa - ($target + 5))
    $bytes[$targetOff] = 0xE9
    [BitConverter]::GetBytes([int]$rel).CopyTo($bytes, $targetOff + 1)
    [IO.File]::WriteAllBytes($Exe, $bytes)
}

function Find-HeImportSlot([byte[]]$Bytes, [int]$Optional, $Sections, [string]$Dll, [string]$Function) {
    $import = Convert-HeOffset $Sections ([BitConverter]::ToUInt32($Bytes, $Optional + 104))
    $imageBase = [BitConverter]::ToUInt32($Bytes, $Optional + 28)
    while ($true) {
        $nameRva = [BitConverter]::ToUInt32($Bytes, $import + 12)
        $first = [BitConverter]::ToUInt32($Bytes, $import + 16)
        $lookup = [BitConverter]::ToUInt32($Bytes, $import)
        if ($nameRva -eq 0 -and $first -eq 0) { break }
        if ($lookup -eq 0) { $lookup = $first }
        $dllName = Read-HeAscii $Bytes (Convert-HeOffset $Sections $nameRva)
        $slot = 0
        while ($true) {
            $entry = [BitConverter]::ToUInt32($Bytes, (Convert-HeOffset $Sections ($lookup + $slot)))
            if ($entry -eq 0) { break }
            if (($entry -band 0x80000000) -eq 0 -and $dllName -ieq $Dll) {
                $func = Read-HeAscii $Bytes ((Convert-HeOffset $Sections $entry) + 2)
                if ($func -eq $Function) { return [uint32]($imageBase + $first + $slot) }
            }
            $slot += 4
        }
        $import += 20
    }
    throw "The game program does not call $Function."
}

function Find-HeImportThunk([byte[]]$Bytes, [int]$Optional, $Sections, [string]$Dll, [string]$Function) {
    $iat = Find-HeImportSlot $Bytes $Optional $Sections $Dll $Function
    $needle = [BitConverter]::GetBytes([uint32]$iat)
    $found = -1
    for ($i = 0; $i -le $Bytes.Length - 6; $i++) {
        if ($Bytes[$i] -eq 0xFF -and $Bytes[$i + 1] -eq 0x25 -and $Bytes[$i + 2] -eq $needle[0] -and $Bytes[$i + 3] -eq $needle[1] -and $Bytes[$i + 4] -eq $needle[2] -and $Bytes[$i + 5] -eq $needle[3]) {
            if ($found -ge 0) { throw "The $Function call was found more than once in the game program." }
            $found = $i
        }
    }
    if ($found -lt 0) { throw "The $Function call in the game program was not found." }
    $imageBase = [BitConverter]::ToUInt32($Bytes, $Optional + 28)
    $imageBase + (Get-HeRva $Sections $found)
}

function Get-HeRva($Sections, [int]$Offset) {
    foreach ($section in $Sections) {
        if ($section.Raw -gt 0 -and $Offset -ge $section.Raw -and $Offset -lt ($section.Raw + $section.RawSize)) {
            return [int]($section.VirtualAddress + ($Offset - $section.Raw))
        }
    }
    throw 'The screen-size call is outside the game program.'
}

function Find-HeMetricsThunk([byte[]]$Bytes, [int]$Optional, $Sections) {
    $importRva = [BitConverter]::ToUInt32($Bytes, $Optional + 104)
    $import = Convert-HeOffset $Sections $importRva
    $iat = 0
    while ($true) {
        $nameRva = [BitConverter]::ToUInt32($Bytes, $import + 12)
        $first = [BitConverter]::ToUInt32($Bytes, $import + 16)
        $lookup = [BitConverter]::ToUInt32($Bytes, $import)
        if ($nameRva -eq 0 -and $first -eq 0) { break }
        if ($lookup -eq 0) { $lookup = $first }
        $dll = Read-HeAscii $Bytes (Convert-HeOffset $Sections $nameRva)
        $slot = 0
        while ($true) {
            $entryAt = Convert-HeOffset $Sections ($lookup + $slot)
            $entry = [BitConverter]::ToUInt32($Bytes, $entryAt)
            if ($entry -eq 0) { break }
            if (($entry -band 0x80000000) -eq 0) {
                $func = Read-HeAscii $Bytes ((Convert-HeOffset $Sections $entry) + 2)
                if ($dll -ieq 'USER32.dll' -and $func -eq 'GetSystemMetrics') {
                    $iat = [BitConverter]::ToUInt32($Bytes, $Optional + 28) + $first + $slot
                }
            }
            $slot += 4
        }
        $import += 20
    }
    if (-not $iat) { throw 'The game program does not ask Windows for the screen size.' }
    $hook = $Sections | Where-Object Name -eq '.hefix'
    if ($hook) {
        $imageBase = [BitConverter]::ToUInt32($Bytes, $Optional + 28)
        for ($i = 0; $i -le $Bytes.Length - 6; $i++) {
            if ($Bytes[$i] -ne 0xE9 -or $Bytes[$i + 5] -ne 0x90) { continue }
            $inSection = $false
            foreach ($section in $Sections) {
                if ($section.Raw -gt 0 -and $i -ge $section.Raw -and $i -lt ($section.Raw + $section.RawSize)) { $inSection = $true }
            }
            if (-not $inSection) { continue }
            $rel = [BitConverter]::ToInt32($Bytes, $i + 1)
            $from = $imageBase + (Get-HeRva $Sections $i) + 5
            if (($from + $rel) -eq ($imageBase + $hook.VirtualAddress)) { return $i }
        }
        throw 'The window fix is incomplete in the game program.'
    }
    $needle = [BitConverter]::GetBytes([uint32]$iat)
    $found = -1
    for ($i = 0; $i -le $Bytes.Length - 6; $i++) {
        if ($Bytes[$i] -eq 0xFF -and $Bytes[$i + 1] -eq 0x25 -and $Bytes[$i + 2] -eq $needle[0] -and $Bytes[$i + 3] -eq $needle[1] -and $Bytes[$i + 4] -eq $needle[2] -and $Bytes[$i + 5] -eq $needle[3]) {
            if ($found -ge 0) { throw 'The screen-size call was found more than once in the game program.' }
            $found = $i
        }
    }
    if ($found -lt 0) { throw 'The screen-size call in the game program was not found.' }
    $found
}

function Convert-HeOffset($Sections, [uint32]$Rva) {
    foreach ($section in $Sections) {
        $span = [Math]::Max($section.VirtualSize, $section.RawSize)
        if ($section.Raw -gt 0 -and $Rva -ge $section.VirtualAddress -and $Rva -lt ($section.VirtualAddress + $span)) {
            return [int]($section.Raw + ($Rva - $section.VirtualAddress))
        }
    }
    throw 'The game program has a broken Windows header.'
}

function Read-HeAscii([byte[]]$Bytes, [int]$Offset) {
    $end = $Offset
    while ($end -lt $Bytes.Length -and $Bytes[$end] -ne 0) { $end++ }
    [Text.Encoding]::ASCII.GetString($Bytes, $Offset, $end - $Offset)
}

function Find-HeMetricsIat([byte[]]$Bytes, [int]$Optional, $Sections) {
    $import = Convert-HeOffset $Sections ([BitConverter]::ToUInt32($Bytes, $Optional + 104))
    $iat = 0
    while ($true) {
        $nameRva = [BitConverter]::ToUInt32($Bytes, $import + 12)
        $first = [BitConverter]::ToUInt32($Bytes, $import + 16)
        $lookup = [BitConverter]::ToUInt32($Bytes, $import)
        if ($nameRva -eq 0 -and $first -eq 0) { break }
        if ($lookup -eq 0) { $lookup = $first }
        $dll = Read-HeAscii $Bytes (Convert-HeOffset $Sections $nameRva)
        $slot = 0
        while ($true) {
            $entry = [BitConverter]::ToUInt32($Bytes, (Convert-HeOffset $Sections ($lookup + $slot)))
            if ($entry -eq 0) { break }
            if (($entry -band 0x80000000) -eq 0) {
                $func = Read-HeAscii $Bytes ((Convert-HeOffset $Sections $entry) + 2)
                if ($dll -ieq 'USER32.dll' -and $func -eq 'GetSystemMetrics') {
                    $iat = [BitConverter]::ToUInt32($Bytes, $Optional + 28) + $first + $slot
                }
            }
            $slot += 4
        }
        $import += 20
    }
    if (-not $iat) { throw 'The game program does not ask Windows for the screen size.' }
    [uint32]$iat
}

# Early engines jump through one GetSystemMetrics thunk. Later engines call the import from many places.
function Test-HeLaterEngine([byte[]]$Bytes) {
    if ($Bytes.Length -lt 0x40 -or $Bytes[0] -ne 0x4D -or $Bytes[1] -ne 0x5A) { return $false }
    $pe = [BitConverter]::ToInt32($Bytes, 0x3C)
    if ($pe -lt 0 -or $pe + 24 -gt $Bytes.Length) { return $false }
    $optional = $pe + 24
    if ([BitConverter]::ToUInt16($Bytes, $optional) -ne 0x10B) { return $false }
    $sectionCount = [BitConverter]::ToUInt16($Bytes, $pe + 6)
    $optionalSize = [BitConverter]::ToUInt16($Bytes, $pe + 20)
    $sectionTable = $optional + $optionalSize
    $sections = @()
    for ($i = 0; $i -lt $sectionCount; $i++) {
        $at = $sectionTable + $i * 40
        $sections += [pscustomobject]@{
            Name = [Text.Encoding]::ASCII.GetString($Bytes, $at, 8).Trim([char]0)
            VirtualSize = [BitConverter]::ToUInt32($Bytes, $at + 8)
            VirtualAddress = [BitConverter]::ToUInt32($Bytes, $at + 12)
            RawSize = [BitConverter]::ToUInt32($Bytes, $at + 16)
            Raw = [BitConverter]::ToUInt32($Bytes, $at + 20)
        }
    }
    try { $iat = Find-HeMetricsIat $Bytes $optional $sections } catch { return $false }
    $needle = [BitConverter]::GetBytes([uint32]$iat)
    $hook = $sections | Where-Object Name -eq '.hefix'
    for ($i = 0; $i -le $Bytes.Length - 6; $i++) {
        if ($hook -and $i -ge $hook.Raw -and $i -lt ($hook.Raw + $hook.RawSize)) { continue }
        if ($Bytes[$i] -eq 0xFF -and $Bytes[$i + 1] -eq 0x25 -and $Bytes[$i + 2] -eq $needle[0] -and $Bytes[$i + 3] -eq $needle[1] -and $Bytes[$i + 4] -eq $needle[2] -and $Bytes[$i + 5] -eq $needle[3]) {
            return $false
        }
    }
    $true
}

function Find-HeLaterMetricsSites([byte[]]$Bytes, [uint32]$Iat) {
    $needle = [BitConverter]::GetBytes($Iat)
    $sites = @()
    $movPop = @{ 0x05 = 0x58; 0x0D = 0x59; 0x15 = 0x5A; 0x1D = 0x5B; 0x2D = 0x5D; 0x35 = 0x5E; 0x3D = 0x5F }
    for ($i = 0; $i -le $Bytes.Length - 6; $i++) {
        if ($Bytes[$i + 2] -ne $needle[0] -or $Bytes[$i + 3] -ne $needle[1] -or $Bytes[$i + 4] -ne $needle[2] -or $Bytes[$i + 5] -ne $needle[3]) { continue }
        if ($Bytes[$i] -eq 0xFF -and $Bytes[$i + 1] -eq 0x15) {
            $sites += [pscustomobject]@{ Offset = $i; Kind = 'call'; Pop = 0 }
        }
        elseif ($Bytes[$i] -eq 0x8B -and $movPop.ContainsKey([int]$Bytes[$i + 1])) {
            $sites += [pscustomobject]@{ Offset = $i; Kind = 'mov'; Pop = [byte]$movPop[[int]$Bytes[$i + 1]] }
        }
    }
    $sites
}

# A later engine that already has the window stub can still hold a screen-size call the first fix missed.
function Repair-HeLaterMetricsSites([string]$Exe, [byte[]]$Bytes, [int]$Optional, $Sections, $Hook) {
    $iat = Find-HeMetricsIat $Bytes $Optional $Sections
    $sites = @(Find-HeLaterMetricsSites $Bytes $iat | Where-Object { $_.Offset -lt $Hook.Raw -or $_.Offset -ge ($Hook.Raw + $Hook.RawSize) })
    if ($sites.Count -lt 1) { return }
    $imageBase = [BitConverter]::ToUInt32($Bytes, $Optional + 28)
    $stubVa = $imageBase + $Hook.VirtualAddress
    $relocs = [System.Collections.Generic.List[uint32]](Get-HeRelocs $Bytes $Optional $Sections)
    foreach ($site in $sites) {
        $siteRva = Get-HeRva $Sections $site.Offset
        if ($site.Kind -eq 'call') {
            $rel = [int]($stubVa - ($imageBase + $siteRva + 5))
            $Bytes[$site.Offset] = 0xE8
            [BitConverter]::GetBytes([int]$rel).CopyTo($Bytes, $site.Offset + 1)
            $Bytes[$site.Offset + 5] = 0x90
            [void]$relocs.Remove([uint32]($siteRva + 2))
        }
        else {
            $Bytes[$site.Offset] = 0x68
            [BitConverter]::GetBytes([uint32]$stubVa).CopyTo($Bytes, $site.Offset + 1)
            $Bytes[$site.Offset + 5] = $site.Pop
            [void]$relocs.Remove([uint32]($siteRva + 2))
            if ($relocs -notcontains [uint32]($siteRva + 1)) { [void]$relocs.Add([uint32]($siteRva + 1)) }
        }
    }
    $pe = [BitConverter]::ToInt32($Bytes, 0x3C)
    if ($relocs.Count -gt 0) { $Bytes = Set-HeRelocs $Bytes $pe $Optional $Sections $relocs }
    [IO.File]::WriteAllBytes($Exe, $Bytes)
}

# This screen is not 256 colours, so the game shows a warning before it starts. The picture does not need that mode.
# Later engines keep the warning text in the display module and open dialog 119 unless DontWarnAboutVideoMode is set.
function Repair-HeVideoWarning([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) { throw "The game program was not found: $Exe" }
    $bytes = [IO.File]::ReadAllBytes($Exe)
    $mark = [Text.Encoding]::ASCII.GetString($bytes)
    if (-not $mark.Contains('DontWarnAboutVideoMode') -and -not $mark.Contains('VideoColorMsg')) { return }
    $changed = $false
    if ($mark.Contains('DontWarnAboutVideoMode')) {
        $found = -1
        for ($i = 0; $i -le $bytes.Length - 12; $i++) {
            if ($bytes[$i] -ne 0xE8 -or $bytes[$i + 5] -ne 0x85 -or $bytes[$i + 6] -ne 0xC0) { continue }
            if ($bytes[$i + 7] -ne 0x75 -and $bytes[$i + 7] -ne 0xEB) { continue }
            if ($bytes[$i + 8] -ne 0x19 -or $bytes[$i + 9] -ne 0x6A -or $bytes[$i + 10] -ne 0x00) { continue }
            if ($bytes[$i + 11] -ne 0x6A -or $bytes[$i + 12] -ne 0x77) { continue }
            if ($found -ge 0) { throw 'The video warning was found more than once in the game program.' }
            $found = $i + 7
        }
        if ($found -lt 0) { throw 'This game program does not have the video warning this fix knows.' }
        if ($bytes[$found] -ne 0xEB) { $bytes[$found] = 0xEB; $changed = $true }
    }
    if ($mark.Contains('VideoColorMsg')) {
        $found = -1
        for ($i = 0; $i -le $bytes.Length - 10; $i++) {
            if ($bytes[$i] -ne 0xE8 -or $bytes[$i + 5] -ne 0x83 -or $bytes[$i + 6] -ne 0xF8 -or $bytes[$i + 7] -ne 0x01) { continue }
            if ($bytes[$i + 8] -ne 0x75 -and $bytes[$i + 8] -ne 0xEB) { continue }
            if ($bytes[$i + 9] -ne 0x16 -or $bytes[$i + 10] -ne 0x68) { continue }
            if ($found -ge 0) { throw 'The video warning was found more than once in the game program.' }
            $found = $i + 8
        }
        if ($found -ge 0 -and $bytes[$found] -ne 0xEB) { $bytes[$found] = 0xEB; $changed = $true }
    }
    if ($changed) { [IO.File]::WriteAllBytes($Exe, $bytes) }
}

function Get-HeRelocs([byte[]]$Bytes, [int]$Optional, $Sections) {
    $relocRva = [BitConverter]::ToUInt32($Bytes, $Optional + 136)
    $relocSize = [BitConverter]::ToUInt32($Bytes, $Optional + 140)
    $found = @()
    if (-not $relocRva -or -not $relocSize) { return $found }
    $at = Convert-HeOffset $Sections $relocRva
    $end = $at + $relocSize
    while ($at + 8 -le $end) {
        $page = [BitConverter]::ToUInt32($Bytes, $at)
        $block = [BitConverter]::ToUInt32($Bytes, $at + 4)
        if ($block -lt 8) { break }
        for ($i = 8; $i + 1 -lt $block; $i += 2) {
            $entry = [BitConverter]::ToUInt16($Bytes, $at + $i)
            $type = $entry -shr 12
            if ($type -eq 3) { $found += [uint32]($page + ($entry -band 0xFFF)) }
        }
        $at += $block
    }
    $found
}

function Set-HeRelocs([byte[]]$Bytes, [int]$Pe, [int]$Optional, $Sections, $Relocs) {
    $relocSection = $Sections | Where-Object Name -eq '.reloc'
    if (-not $relocSection) { throw 'The game program has no relocation table for the window fix.' }
    $pages = @{}
    foreach ($rva in ($Relocs | Sort-Object -Unique)) {
        $page = [uint32]($rva -band 0xFFFFF000)
        if (-not $pages.ContainsKey($page)) { $pages[$page] = New-Object System.Collections.Generic.List[uint32] }
        [void]$pages[$page].Add([uint32]$rva)
    }
    $blob = New-Object System.Collections.Generic.List[byte]
    foreach ($page in ($pages.Keys | Sort-Object)) {
        $entries = @($pages[$page] | Sort-Object)
        $block = 8 + 2 * $entries.Count
        if ($block % 4) { $block += 2 }
        $blob.AddRange([BitConverter]::GetBytes([uint32]$page))
        $blob.AddRange([BitConverter]::GetBytes([uint32]$block))
        foreach ($rva in $entries) { $blob.AddRange([BitConverter]::GetBytes([uint16](0x3000 + ($rva -band 0xFFF)))) }
        if ((8 + 2 * $entries.Count) % 4) { $blob.AddRange([byte[]](0, 0)) }
    }
    $needed = $blob.Count
    $fileAlign = [BitConverter]::ToUInt32($Bytes, $Optional + 36)
    $rawSize = [uint32]([Math]::Ceiling($needed / $fileAlign) * $fileAlign)
    $raw = [int]$relocSection.Raw
    if ($raw + $rawSize -gt $Bytes.Length) {
        $grown = New-Object byte[] ($raw + $rawSize)
        [Array]::Copy($Bytes, $grown, $Bytes.Length)
        $Bytes = $grown
    }
    for ($i = 0; $i -lt $rawSize; $i++) { $Bytes[$raw + $i] = 0 }
    for ($i = 0; $i -lt $needed; $i++) { $Bytes[$raw + $i] = $blob[$i] }
    $sectionTable = $Optional + [BitConverter]::ToUInt16($Bytes, $Pe + 20)
    $sectionCount = [BitConverter]::ToUInt16($Bytes, $Pe + 6)
    for ($i = 0; $i -lt $sectionCount; $i++) {
        $at = $sectionTable + $i * 40
        $name = [Text.Encoding]::ASCII.GetString($Bytes, $at, 8).Trim([char]0)
        if ($name -ne '.reloc') { continue }
        # Shrinking this size makes the image invalid when a later section follows it.
        $virtualSize = [Math]::Max([BitConverter]::ToUInt32($Bytes, $at + 8), [uint32]$needed)
        [BitConverter]::GetBytes([uint32]$virtualSize).CopyTo($Bytes, $at + 8)
        if ($rawSize -gt [BitConverter]::ToUInt32($Bytes, $at + 16)) {
            [BitConverter]::GetBytes([uint32]$rawSize).CopyTo($Bytes, $at + 16)
        }
    }
    [BitConverter]::GetBytes([uint32]$needed).CopyTo($Bytes, $Optional + 140)
    ,$Bytes
}

# Later engines ask for the screen size from several places, and the loader may move the .A32.
# Each call is pointed at a stub that reports the picture size, and the relocation table is updated to match.
function Repair-HeLaterWindow([string]$Exe, [byte[]]$Bytes, [int]$Pe, [int]$Optional, $Sections, [int]$SectionTable, [int]$SectionCount) {
    if ([BitConverter]::ToUInt16($Bytes, $Optional + 70) -band 0x40) { throw 'This game program moves itself in memory, and the window fix cannot follow that.' }
    $iat = Find-HeMetricsIat $Bytes $Optional $Sections
    $sites = @(Find-HeLaterMetricsSites $Bytes $iat)
    if ($sites.Count -lt 1) { throw 'The screen-size call in the game program was not found.' }
    $size = Find-HePictureSize $Bytes
    $fileAlign = [BitConverter]::ToUInt32($Bytes, $Optional + 36)
    $sectionAlign = [BitConverter]::ToUInt32($Bytes, $Optional + 32)
    $sizeOfHeaders = [BitConverter]::ToUInt32($Bytes, $Optional + 60)
    $headerAt = $SectionTable + $SectionCount * 40
    if ($headerAt + 40 -gt $sizeOfHeaders) { throw 'The game program has no room for the window fix.' }

    $stub = [byte[]](
        0x8B, 0x44, 0x24, 0x04,
        0x83, 0xF8, 0x00,
        0x75, 0x08,
        0xB8, 0, 0, 0, 0,
        0xC2, 0x04, 0x00,
        0x83, 0xF8, 0x01,
        0x75, 0x08,
        0xB8, 0, 0, 0, 0,
        0xC2, 0x04, 0x00,
        0xFF, 0x25, 0, 0, 0, 0
    )
    [BitConverter]::GetBytes([uint32]$size.Width).CopyTo($stub, 10)
    [BitConverter]::GetBytes([uint32]$size.Height).CopyTo($stub, 23)
    [BitConverter]::GetBytes([uint32]$iat).CopyTo($stub, 32)

    $raw = [uint32]([Math]::Ceiling($Bytes.Length / $fileAlign) * $fileAlign)
    $rawSize = [uint32]([Math]::Ceiling($stub.Length / $fileAlign) * $fileAlign)
    $virtualAddress = [uint32]([Math]::Ceiling([BitConverter]::ToUInt32($Bytes, $Optional + 56) / $sectionAlign) * $sectionAlign)
    $imageBase = [BitConverter]::ToUInt32($Bytes, $Optional + 28)
    $stubVa = $imageBase + $virtualAddress

    $out = New-Object byte[] ($raw + $rawSize)
    [Array]::Copy($Bytes, $out, $Bytes.Length)
    [Array]::Copy($stub, 0, $out, $raw, $stub.Length)

    $nameBytes = [Text.Encoding]::ASCII.GetBytes('.hefix')
    [Array]::Clear($out, $headerAt, 40)
    [Array]::Copy($nameBytes, 0, $out, $headerAt, $nameBytes.Length)
    [BitConverter]::GetBytes([uint32]$stub.Length).CopyTo($out, $headerAt + 8)
    [BitConverter]::GetBytes([uint32]$virtualAddress).CopyTo($out, $headerAt + 12)
    [BitConverter]::GetBytes([uint32]$rawSize).CopyTo($out, $headerAt + 16)
    [BitConverter]::GetBytes([uint32]$raw).CopyTo($out, $headerAt + 20)
    [BitConverter]::GetBytes([uint32]0x60000020).CopyTo($out, $headerAt + 36)
    [BitConverter]::GetBytes([uint16]($SectionCount + 1)).CopyTo($out, $Pe + 6)
    [BitConverter]::GetBytes([uint32]($virtualAddress + $sectionAlign)).CopyTo($out, $Optional + 56)

    $relocs = [System.Collections.Generic.List[uint32]](Get-HeRelocs $Bytes $Optional $Sections)
    foreach ($site in $sites) {
        $siteRva = Get-HeRva $Sections $site.Offset
        if ($site.Kind -eq 'call') {
            $rel = [int]($stubVa - ($imageBase + $siteRva + 5))
            $out[$site.Offset] = 0xE8
            [BitConverter]::GetBytes([int]$rel).CopyTo($out, $site.Offset + 1)
            $out[$site.Offset + 5] = 0x90
            [void]$relocs.Remove([uint32]($siteRva + 2))
        }
        else {
            $out[$site.Offset] = 0x68
            [BitConverter]::GetBytes([uint32]$stubVa).CopyTo($out, $site.Offset + 1)
            $out[$site.Offset + 5] = $site.Pop
            [void]$relocs.Remove([uint32]($siteRva + 2))
            if ($relocs -notcontains [uint32]($siteRva + 1)) { [void]$relocs.Add([uint32]($siteRva + 1)) }
        }
    }
    if ($relocs -notcontains [uint32]($virtualAddress + 32)) { [void]$relocs.Add([uint32]($virtualAddress + 32)) }

    $newSections = @($Sections) + @([pscustomobject]@{
        Name = '.hefix'; VirtualSize = [uint32]$stub.Length; VirtualAddress = $virtualAddress; RawSize = $rawSize; Raw = $raw
    })
    $relocSection = $newSections | Where-Object Name -eq '.reloc'
    if ($relocSection) { $out = Set-HeRelocs $out $Pe $Optional $newSections $relocs }
    [IO.File]::WriteAllBytes($Exe, $out)
}

function Find-HePictureSize([byte[]]$Bytes) {
    $found = @()
    for ($i = 0; $i -le $Bytes.Length - 20; $i++) {
        if ($Bytes[$i] -ne 0xC7 -or $Bytes[$i + 1] -ne 0x05 -or $Bytes[$i + 8] -ne 0 -or $Bytes[$i + 9] -ne 0) { continue }
        if ($Bytes[$i + 10] -ne 0xC7 -or $Bytes[$i + 11] -ne 0x05 -or $Bytes[$i + 18] -ne 0 -or $Bytes[$i + 19] -ne 0) { continue }
        $widthAt = [BitConverter]::ToUInt32($Bytes, $i + 2)
        $heightAt = [BitConverter]::ToUInt32($Bytes, $i + 12)
        if ($heightAt -ne ($widthAt + 4)) { continue }
        $width = [BitConverter]::ToUInt32($Bytes, $i + 6)
        $height = [BitConverter]::ToUInt32($Bytes, $i + 16)
        if ($width -ge 320 -and $width -le 1280 -and $height -ge 200 -and $height -le 1024) {
            $found += [pscustomobject]@{ Width = [int]$width; Height = [int]$height }
        }
    }
    if ($found.Count -lt 1) { throw 'This game program does not name a picture size this fix can use.' }
    # The game keeps its drawing size and the doubled size it shows. The window has to match the size it shows.
    $found | Sort-Object { $_.Width * $_.Height } -Descending | Select-Object -First 1
}

# The game opens the last sound device in its list, which on this computer is the headphones.
# Leaving the device number unset makes Windows open the speakers currently selected in Windows.
# The original program on the disc is left unchanged.
function Repair-HeSound([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) { throw "The game program was not found: $Exe" }
    $bytes = [IO.File]::ReadAllBytes($Exe)
    $patterns = @(
        @{ Before = [byte[]](0x89, 0x6C, 0x24, 0x10, 0x45, 0x3B, 0xDD); After = [byte[]](0x90, 0x90, 0x90, 0x90, 0x45, 0x3B, 0xDD) },
        @{ Before = [byte[]](0x89, 0x6C, 0x24, 0x58, 0x45, 0x3B, 0xEB); After = [byte[]](0x90, 0x90, 0x90, 0x90, 0x45, 0x3B, 0xEB) }
    )
    $found = -1
    $already = $false
    foreach ($pattern in $patterns) {
        $before = $pattern.Before
        $after = $pattern.After
        for ($i = 0; $i -le $bytes.Length - $before.Length; $i++) {
            $sameBefore = $true; $sameAfter = $true
            for ($k = 0; $k -lt $before.Length; $k++) {
                if ($bytes[$i + $k] -ne $before[$k]) { $sameBefore = $false }
                if ($bytes[$i + $k] -ne $after[$k]) { $sameAfter = $false }
            }
            if ($sameBefore) { if ($found -ge 0) { throw 'The sound device choice was found more than once in the game program.' }; $found = $i }
            if ($sameAfter) { $already = $true }
        }
    }
    if ($found -lt 0) {
        if ($already) { return }
        throw 'This game program does not have the sound device choice this fix knows.'
    }
    for ($k = 0; $k -lt 4; $k++) { $bytes[$found + $k] = 0x90 }
    [IO.File]::WriteAllBytes($Exe, $bytes)
}

# The name Windows gives the speakers, shortened the way this game's sound list shortens it.
function Get-HeSoundCardName {
    if (-not ('DustoffAudio' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class DustoffAudio {
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class Enumer { }
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumerator {
    int NotImpl1();
    [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
  }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDevice {
    int Activate();
    [PreserveSig] int OpenPropertyStore(int access, out IPropertyStore store);
  }
  [StructLayout(LayoutKind.Sequential)] struct PROPERTYKEY { public Guid fmtid; public int pid; }
  [StructLayout(LayoutKind.Explicit)] struct PROPVARIANT {
    [FieldOffset(0)] public short vt;
    [FieldOffset(8)] public IntPtr pointer;
  }
  [Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPropertyStore {
    [PreserveSig] int GetCount(out int count);
    [PreserveSig] int GetAt(int index, out PROPERTYKEY key);
    [PreserveSig] int GetValue(ref PROPERTYKEY key, out PROPVARIANT value);
  }
  [DllImport("ole32.dll")] static extern int PropVariantClear(ref PROPVARIANT pvar);
  [DllImport("winmm.dll")] static extern int waveOutGetNumDevs();
  [DllImport("winmm.dll", CharSet = CharSet.Ansi)] static extern int waveOutGetDevCaps(IntPtr id, IntPtr caps, int size);
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
  struct WAVEOUTCAPS {
    public short mid, pid; public int driver;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string name;
    public int formats; public short channels, reserved; public int support;
  }
  public static string DefaultName() {
    var enumerator = (IMMDeviceEnumerator)(new Enumer());
    IMMDevice device;
    Marshal.ThrowExceptionForHR(enumerator.GetDefaultAudioEndpoint(0, 1, out device));
    IPropertyStore store;
    Marshal.ThrowExceptionForHR(device.OpenPropertyStore(0, out store));
    var key = new PROPERTYKEY { fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), pid = 14 };
    PROPVARIANT value;
    Marshal.ThrowExceptionForHR(store.GetValue(ref key, out value));
    string name = value.vt == 31 ? Marshal.PtrToStringUni(value.pointer) : "";
    PropVariantClear(ref value);
    return name;
  }
  public static byte[] WaveBytes(int index) {
    int size = Marshal.SizeOf(typeof(WAVEOUTCAPS));
    IntPtr caps = Marshal.AllocHGlobal(size);
    try {
      for (int i = 0; i < size; i++) Marshal.WriteByte(caps, i, 0);
      waveOutGetDevCaps((IntPtr)index, caps, size);
      int length = 0;
      while (length < 31 && Marshal.ReadByte(caps, 8 + length) != 0) length++;
      byte[] name = new byte[length];
      Marshal.Copy(IntPtr.Add(caps, 8), name, 0, length);
      return name;
    } finally { Marshal.FreeHGlobal(caps); }
  }
  public static int WaveCount() { return waveOutGetNumDevs(); }
}
"@
    }
    $endpoint = [DustoffAudio]::DefaultName()
    # The speaker list uses the Western byte for the dash in a device name. Keep those bytes as they are.
    $western = [Text.Encoding]::GetEncoding(1252)
    $best = $null
    for ($i = 0; $i -lt [DustoffAudio]::WaveCount(); $i++) {
        $bytes = [DustoffAudio]::WaveBytes($i)
        if (-not $bytes -or $bytes.Length -eq 0) { continue }
        $name = $western.GetString($bytes)
        if ($endpoint.StartsWith($name) -and (-not $best -or $bytes.Length -gt $best.Length)) { $best = $bytes }
    }
    if (-not $best) { throw "The current speakers were not found in the game's sound list: $endpoint" }
    ,$best
}

# Humongous games read hegames.ini from the Windows folder. Without administrator rights that write lands in the VirtualStore.
# Latin-1 keeps every byte the game wrote, including the speaker name.
function Set-HeGamesIni([string]$GameDir, [string]$Project) {
    $dir = Join-Path $env:LOCALAPPDATA 'VirtualStore\Windows'
    New-Item -ItemType Directory -Force $dir | Out-Null
    # This game keeps its saves in C:\hegames.
    if (-not (Test-Path -LiteralPath 'C:\hegames')) { New-Item -ItemType Directory -Path 'C:\hegames' | Out-Null }
    $path = Join-Path $dir 'hegames.ini'
    $ansi = [Text.Encoding]::GetEncoding(28591)
    $text = if (Test-Path -LiteralPath $path) { [IO.File]::ReadAllText($path, $ansi) } else { '' }
    if ($text -notmatch '(?m)^\[General\]') { $text = "[General]`r`nProject=$Project`r`n" + $text }
    else { $text = [regex]::Replace($text, '(?m)^Project=.*$', "Project=$Project") }
    $section = "[$Project]"
    $line = "TLKPath=$GameDir\"
    if ($text -notmatch "(?m)^\[$([regex]::Escape($Project))\]") { $text = $text.TrimEnd() + "`r`n$section`r`n$line`r`n" }
    elseif ($text -match "(?ms)^\[$([regex]::Escape($Project))\].*?(?=^\[|\z)") {
        $block = $Matches[0]
        $updated = if ($block -match '(?m)^TLKPath=') { [regex]::Replace($block, '(?m)^TLKPath=.*$', $line) } else { $block.TrimEnd() + "`r`n$line`r`n" }
        $text = $text.Replace($block, $updated)
    }
    $sound = $ansi.GetString([byte[]](Get-HeSoundCardName))
    if ($text -notmatch '(?m)^\[MyComputer\]') { $text = $text.TrimEnd() + "`r`n[MyComputer]`r`nLastSoundCardName=$sound`r`n" }
    elseif ($text -match '(?m)^LastSoundCardName=') { $text = [regex]::Replace($text, '(?m)^LastSoundCardName=.*$', "LastSoundCardName=$sound") }
    else { $text = [regex]::Replace($text, '(?m)^\[MyComputer\]\r?\n', "[MyComputer]`r`nLastSoundCardName=$sound`r`n") }
    # Later discs ask to copy a few files to the hard drive on first start. Those files already
    # sit in the installation folder, and the game looks for them there. Record that path so the
    # copy window does not appear. The game's own installer refuses that folder, because the file
    # is already there.
    foreach ($file in @(Get-HeRequiredFiles $GameDir $Project)) {
        $text = Set-HeIniValue $text $Project $file.Key $file.Source
    }
    [IO.File]::WriteAllText($path, $text, $ansi)
}

function Set-HeIniValue([string]$Text, [string]$Section, [string]$Key, [string]$Value) {
    $line = "$Key=$Value"
    if ($Text -notmatch "(?m)^\[$([regex]::Escape($Section))\]") { return $Text.TrimEnd() + "`r`n[$Section]`r`n$line`r`n" }
    if ($Text -match "(?ms)^\[$([regex]::Escape($Section))\].*?(?=^\[|\z)") {
        $block = $Matches[0]
        $updated = if ($block -match "(?m)^$([regex]::Escape($Key))=") { [regex]::Replace($block, "(?m)^$([regex]::Escape($Key))=.*$", $line) } else { $block.TrimEnd() + "`r`n$line`r`n" }
        return $Text.Replace($block, $updated)
    }
    $Text
}

# The first-run check compares the installed file with the copy in the game folder. It opens both
# without sharing, so the check fails when both paths are the same file. Allow a second read.
function Repair-HeSameFileCheck([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) { throw "The game program was not found: $Exe" }
    $bytes = [IO.File]::ReadAllBytes($Exe)
    $found = -1
    for ($i = 0; $i -le $bytes.Length - 40; $i++) {
        if ($bytes[$i] -ne 0x83 -or $bytes[$i + 1] -ne 0xEC -or $bytes[$i + 2] -ne 0x10) { continue }
        if ($bytes[$i + 3] -ne 0x53 -or $bytes[$i + 4] -ne 0x56 -or $bytes[$i + 5] -ne 0x57) { continue }
        if ($bytes[$i + 8] -ne 0x8B -or $bytes[$i + 9] -ne 0x44 -or $bytes[$i + 10] -ne 0x24 -or $bytes[$i + 11] -ne 0x24) { continue }
        $share1 = -1; $share2 = -1
        for ($k = $i; $k -lt $i + 0xB0 -and $k -le $bytes.Length - 7; $k++) {
            if ($bytes[$k] -eq 0x6A -and $bytes[$k + 2] -eq 0x68 -and $bytes[$k + 3] -eq 0x00 -and $bytes[$k + 4] -eq 0x00 -and $bytes[$k + 5] -eq 0x00 -and $bytes[$k + 6] -eq 0x80) {
                if ($share1 -lt 0) { $share1 = $k + 1 } elseif ($share2 -lt 0) { $share2 = $k + 1 }
            }
        }
        if ($share1 -ge 0 -and $share2 -ge 0) {
            if ($found -ge 0) { throw 'The installed-file check was found more than once in the game program.' }
            $found = $i
            if ($bytes[$share1] -eq 0x01 -and $bytes[$share2] -eq 0x01) { return }
            if ($bytes[$share1] -ne 0x00 -or $bytes[$share2] -ne 0x00) { throw 'The installed-file check is not the one this fix changes.' }
            $bytes[$share1] = 0x01
            $bytes[$share2] = 0x01
            [IO.File]::WriteAllBytes($Exe, $bytes)
            return
        }
    }
    if (Test-HeLaterEngine $bytes) { throw 'The installed-file check was not found in the game program.' }
}

# The disc INF lists files that must live on the hard drive, such as PuttRace.(b) for DISK2FILE.
# This tool already copies them into the installation folder.
function Get-HeRequiredFiles([string]$GameDir, [string]$Project) {
    $inf = Join-Path $GameDir "$Project.INF"
    if (-not (Test-Path -LiteralPath $inf)) { return }
    $latin = [Text.Encoding]::GetEncoding(28591)
    $lines = [IO.File]::ReadAllLines($inf, $latin)
    $inRequired = $false
    $names = @{}
    $keys = @{}
    foreach ($line in $lines) {
        if ($line -match '^\[(.+)\]') { $inRequired = $Matches[1] -eq 'Required'; continue }
        if (-not $inRequired) { continue }
        if ($line -match '^PC-Group(\d+)File(\d+)Name=(.+)$') { $names["$($Matches[1]).$($Matches[2])"] = $Matches[3].Trim() }
        elseif ($line -match '^PC-Group(\d+)File(\d+)Key=(.+)$') { $keys["$($Matches[1]).$($Matches[2])"] = $Matches[3].Trim() }
    }
    foreach ($id in $names.Keys) {
        if (-not $keys[$id]) { continue }
        $name = $names[$id]
        $source = Get-ChildItem -LiteralPath $GameDir -File | Where-Object { $_.Name -ieq $name } | Select-Object -First 1
        if (-not $source) { throw "The required game file '$name' was not found in '$GameDir'." }
        [pscustomobject]@{ Name = $name; Key = $keys[$id]; Source = $source.FullName }
    }
}
