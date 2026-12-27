<#
.SYNOPSIS
  Gets the programs Odkurzacz-GameDiscDustoff needs, if they are missing: 7-Zip (with winget), Magpie, cnc-ddraw, dgVoodoo2 and winevdm (into helpers\).
  Install-Game.ps1 runs this by itself. Returns the path of 7z.exe.
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'src\Common.ps1')
$helpers = Join-Path $PSScriptRoot 'helpers'
$downloads = @(
    @{ Name = 'Magpie'; Test = 'Magpie.exe'; Hash = 'A3F774DCE9D2E050FB0934C362D51D8DB459A2E79E6F937BDB86852312899A9E'
       Url = 'https://github.com/Blinue/Magpie/releases/download/v0.13.0/Magpie-v0.13.0-x64.zip' }
    @{ Name = 'cnc-ddraw'; Test = 'ddraw.dll'; Hash = '0B13AB89A64C9918189B1DADD449EF6ED3CB3B7B19CABD96D8ADBD95505BB908'
       Url = 'https://github.com/FunkyFr3sh/cnc-ddraw/releases/download/v7.1.0.0/cnc-ddraw.zip' }
    @{ Name = 'dgVoodoo2'; Test = 'MS\x86\D3D8.dll'; Hash = '8F711A0CADD8D9B74A5092C2CC2805A07C5ACE9940D5ACD5E2EAF8007C979B9F'
       Url = 'https://github.com/dege-diosg/dgVoodoo2/releases/download/v2.87.8/dgVoodoo2_87_8.zip' }
    @{ Name = 'winevdm'; Test = 'otvdm.exe'; Hash = '842B11AED5FA81F3E1D4272E0EE7D37F1A5A8F936DE825309DDA672835E16FD4'
       Url = 'https://github.com/otya128/winevdm/releases/download/v0.9.0/otvdm-v0.9.0.zip' }
)
New-Item -ItemType Directory -Force $helpers | Out-Null
foreach ($d in $downloads) {
    $dir = Join-Path $helpers $d.Name
    if (Test-Path -LiteralPath (Join-Path $dir $d.Test)) { continue }
    Write-Host "Downloading $($d.Name) ..."
    $zip = Join-Path $helpers "$($d.Name).zip"
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    (New-Object Net.WebClient).DownloadFile($d.Url, $zip)
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $d.Hash) {
        Remove-Item -LiteralPath $zip
        throw "$($d.Name): the download is not the expected file, so it was not used."
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
    Remove-Item -LiteralPath $zip
    # winevdm unpacks into a versioned folder. The rest of this tool looks for otvdm.exe in helpers\winevdm.
    if (-not (Test-Path -LiteralPath (Join-Path $dir $d.Test))) {
        $inner = Get-ChildItem -LiteralPath $dir -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName $d.Test) } | Select-Object -First 1
        if ($inner) {
            Get-ChildItem -LiteralPath $inner.FullName | Move-Item -Destination $dir
            Remove-Item -LiteralPath $inner.FullName -Recurse -Force
        }
    }
}
Set-OtvdmPalette


if (-not (Find-SevenZip)) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { throw 'Please install 7-Zip from https://www.7-zip.org and try again.' }
    Write-Host 'Installing 7-Zip (Windows may ask for permission) ...'
    & winget install --id 7zip.7zip -e --accept-source-agreements --accept-package-agreements | Out-Host
    if (-not (Find-SevenZip)) { throw '7-Zip could not be installed. Please install it from https://www.7-zip.org and try again.' }
}
Find-SevenZip
