# Human Code / Motion Factory Motivate games, such as Disney's Mickey Saves the Day.
# The runtime reads its folders from HKCU\Software\MotionFactory\Steamboat\PATHS.

function Set-MotivatePaths([string]$GameDir) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\MotionFactory\Steamboat\PATHS')
    $key.SetValue('MFDATAPATH', (Join-Path $GameDir 'resources\universal\mofa'))
    $key.SetValue('MFCONTENT', (Join-Path $GameDir 'resources'))
    $key.Close()
}

function Remove-MotivatePaths {
    $user = [Microsoft.Win32.Registry]::CurrentUser
    $user.DeleteSubKeyTree('Software\MotionFactory\Steamboat', $false)
    $parent = $user.OpenSubKey('Software\MotionFactory')
    if ($parent) {
        $empty = $parent.SubKeyCount + $parent.ValueCount -eq 0
        $parent.Close()
        if ($empty) { $user.DeleteSubKey('Software\MotionFactory', $false) }
    }
}
