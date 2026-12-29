<#
.SYNOPSIS
  The window of Odkurzacz-GameDiscDustoff: install games from their disc images, choose how they look, and play them.
  Start it with Odkurzacz-GameDiscDustoff.exe.
.PARAMETER Render
  Only draws the window into this PNG file (for testing). -Select picks a game, -Language en or pl.
#>
param([string]$Render, [string]$Select, [string]$Language)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing
# The window runs inside PowerShell. This name lets the taskbar use this window's own icon.
if (-not ('Dustoff.AppId' -as [type])) {
    Add-Type -Namespace Dustoff -Name AppId -MemberDefinition '[DllImport("shell32.dll", CharSet=CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
}
[void][Dustoff.AppId]::SetCurrentProcessExplicitAppUserModelID('Odkurzacz.GameDiscDustoff')
$root = $PSScriptRoot
$gamesDir = Split-Path $root
$settingsFile = Join-Path $root 'settings.json'
. (Join-Path $root 'src\Common.ps1')

function Read-Json([string]$Path) { [IO.File]::ReadAllText($Path) | ConvertFrom-Json }
function Save-Settings { if (-not $Render) { $script:settings | ConvertTo-Json | Set-Content -LiteralPath $settingsFile -Encoding UTF8 } }

function Get-InstalledGames {
    foreach ($dir in Get-ChildItem -LiteralPath $gamesDir -Directory) {
        $file = Join-Path $dir.FullName 'game.json'
        if (-not (Test-Path -LiteralPath $file)) { continue }
        try { $cfg = Read-Json $file } catch { continue }
        [pscustomobject]@{ Kind = 'Game'; Name = $dir.Name; Dir = $dir.FullName; Config = $cfg; Path = $cfg.Iso }
    }
}

function Get-Images {
    $folder = $script:settings.ImagesFolder
    if (-not $folder -or -not (Test-Path -LiteralPath $folder)) { return }
    Get-ChildItem -LiteralPath $folder -Recurse -Depth 4 -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -eq '.iso' -or $_.Extension -in '.zip', '.7z', '.rar' -and -not (Test-Path -LiteralPath (Join-Path $_.DirectoryName $_.BaseName)) } | Sort-Object Name   # not what is unpacked already
}

# Where the disc image of a game is now. If it was moved, look for it in the folder with the images.
function Find-Disc($Game) {
    if ($Game.Path -and (Test-Path -LiteralPath $Game.Path)) { return $Game.Path }
    if (-not $Game.Path) { return }
    $name = [IO.Path]::GetFileName($Game.Path)
    $script:images | Where-Object { $_.Name -eq $name } | Select-Object -First 1 -ExpandProperty FullName
}

function Get-FixState($Game) {
    foreach ($fix in Get-ChildItem (Join-Path $root 'fixes') -Filter *.ps1) {
        if (& $fix.FullName -GameDir $Game.Dir -Check) {
            if (Get-ChildItem -LiteralPath $Game.Dir -Recurse -Filter *.original | Select-Object -First 1) { return 'FixesApplied' }
            return 'FixesOpen'
        }
    }
    'FixesNone'
}

function Get-GameIcon($Game) {
    try {
        $icon = [Drawing.Icon]::ExtractAssociatedIcon((Join-Path $Game.Dir $Game.Config.Exe))
        $image = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icon.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
        $image.Freeze(); $icon.Dispose(); $image
    }
    catch { }
}

function Add-Header([string]$Text) {
    $block = New-Object Windows.Controls.TextBlock -Property @{ Text = $Text; FontSize = 12; FontWeight = 'SemiBold'; Foreground = '#8A8272'; Margin = '4,8,0,2' }
    [void]$ui.Games.Items.Add((New-Object Windows.Controls.ListBoxItem -Property @{ Content = $block; IsEnabled = $false }))
}

function Add-Entry($Entry) {
    $panel = New-Object Windows.Controls.DockPanel
    if ($Entry.Kind -eq 'Game') {
        $image = New-Object Windows.Controls.Image -Property @{ Width = 32; Height = 32; Margin = '0,0,10,0'; Source = (Get-GameIcon $Entry) }
        [void]$panel.Children.Add($image)
    }
    $label = $Entry.Name; if ($Entry.Kind -eq 'Packed') { $label += "  ($($T.Packed))" }
    $text = New-Object Windows.Controls.TextBlock -Property @{ Text = $label; VerticalAlignment = 'Center'; TextTrimming = 'CharacterEllipsis'; ToolTip = $label }
    if ($Entry.Kind -ne 'Game') { $text.Foreground = '#6B6558' }
    [void]$panel.Children.Add($text)
    [void]$ui.Games.Items.Add((New-Object Windows.Controls.ListBoxItem -Property @{ Content = $panel; Tag = $Entry; Padding = '6,7' }))
}

function Show-FolderBar {
    $steam = $ui.Tabs.SelectedItem -eq $ui.TabSteam
    $ui.LabelImages.Text = if ($steam) { $T.SteamFolder } else { $T.Images }
    $ui.Folder.Text = if ($steam) { $script:settings.SteamFolder } else { $script:settings.ImagesFolder }
}

function Update-List([string]$Keep) {
    Show-FolderBar
    $ui.Games.Items.Clear()
    if ($ui.Tabs.SelectedItem -eq $ui.TabSteam) {
        $games = @(Get-SteamHeGames $script:settings.SteamFolder)
        if ($games) { foreach ($g in $games) { Add-Entry $g } } else { Add-Header $T.NoSteamGames }
    }
    else {
        $script:images = @(Get-Images)
        $games = @(Get-InstalledGames)
        $used = @($games | ForEach-Object { Find-Disc $_ })
        $free = @($script:images | Where-Object { $used -notcontains $_.FullName })
        if ($games) { Add-Header $T.Installed; foreach ($g in $games) { Add-Entry $g } }
        if ($free) {
            Add-Header $T.NotInstalled
            foreach ($f in $free) {
                $kind = if ($f.Extension -eq '.iso') { 'Image' } else { 'Packed' }
                Add-Entry ([pscustomobject]@{ Kind = $kind; Name = $f.BaseName; Path = $f.FullName })
            }
        }
        if (-not $games -and -not $free) { Add-Header $T.NoGames }
    }
    $item = $ui.Games.Items | Where-Object { $_.Tag -and $_.Tag.Name -eq $Keep } | Select-Object -First 1
    if (-not $item) { $item = $ui.Games.Items | Where-Object { $_.Tag.Kind -eq 'Game' } | Select-Object -First 1 }
    $ui.Games.SelectedItem = $item
    Show-Details
}

# What is on a disc image that is not installed yet, in one line.
function Get-ScanText([string]$Path) {
    if (-not (Find-SevenZip)) { return }
    if (-not $script:scans.ContainsKey($Path)) {
        try { $script:scans[$Path] = & (Join-Path $root 'Scan-Disc.ps1') -Iso $Path } catch { $script:scans[$Path] = $null }
    }
    $scan = $script:scans[$Path]
    if (-not $scan) { return }
    $kind = if ($scan.Engine) { $scan.Engine } else { $T.NotSupported }
    if ($scan.Bits -eq 16) { $kind = "$kind, 16-bit" }
    @($scan.Publisher, $kind) -ne $null -join ', '
}

function Show-Details {
    $entry = if ($ui.Games.SelectedItem) { $ui.Games.SelectedItem.Tag }
    $script:entry = $entry
    $ui.Details.Visibility = if ($entry) { 'Visible' } else { 'Collapsed' }
    $ui.Hint.Text = if ($entry) { '' } elseif ($ui.Tabs.SelectedItem -eq $ui.TabSteam) { if ($script:settings.SteamFolder) { $T.ChooseGame } else { $T.ChooseSteamFolder } } elseif ($script:settings.ImagesFolder) { $T.ChooseGame } else { $T.ChooseFolder }
    if (-not $entry) { return }
    $isGame = $entry.Kind -eq 'Game'
    $ui.GameTitle.Text = $entry.Name
    foreach ($row in 'RowLook', 'RowFixes', 'Extras', 'CloseOnPlay') { $ui[$row].Visibility = if ($isGame) { 'Visible' } else { 'Collapsed' } }
    $ui.RowName.Visibility = if ($entry.Kind -eq 'Image') { 'Visible' } else { 'Collapsed' }
    $ui.LabelDisc.Text = if ($entry.Steam) { $T.Folder } elseif ($isGame) { $T.Disc } else { $T.File }
    if ($isGame) {
        $disc = Find-Disc $entry
        if ($entry.Steam) { $ui.Disc.Text = $T.Steam; $ui.Disc.ToolTip = $entry.Dir }
        else { $ui.Disc.Text = if ($disc) { $T.DiscFound } else { $T.DiscMissing }; $ui.Disc.ToolTip = $disc }
        $ui.Fixes.Text = $T.(Get-FixState $entry)
        $ui.Main.Content = $T.Play
        $script:mainAllowed = [bool]$entry.Steam -or [bool]$disc
        $script:filling = $true
        $ui.Look.Items.Clear()
        $looks = $looksOf[(Get-GameScaler $entry.Config)]
        $now = Get-GamePreset $entry.Config $entry.Dir
        $putt = Test-PuttPuttGame $entry.Name $entry.Config.Project
        foreach ($look in $looks) {
            $label = $T.$look
            if ($putt -and $look -eq 'SmoothAI') { $label = $T.SmoothAIBest }
            elseif ($putt -and $look -eq 'AI') { $label = $T.AIPlain }
            $item = New-Object Windows.Controls.ComboBoxItem -Property @{ Content = $label; Tag = $look }
            [void]$ui.Look.Items.Add($item)
            if ($look -eq $now) { $ui.Look.SelectedItem = $item }
        }
        $script:filling = $false
    }
    else {
        $ui.GameName.Text = Get-PlainName $entry.Name
        $ui.Disc.Text = if ($entry.Kind -eq 'Packed') { $T.UnpackFirst } else { "$([IO.Path]::GetFileName($entry.Path))
$(Get-ScanText $entry.Path)" }
        $ui.Disc.ToolTip = $entry.Path
        $ui.Main.Content = $T.Install
        $script:mainAllowed = $entry.Kind -eq 'Image'
    }
    Set-Busy $script:busy
    if ($entry -and $entry.Steam) { $ui.Uninstall.IsEnabled = $false }
}

function Set-Busy([bool]$Busy) {
    $script:busy = $Busy
    foreach ($name in 'Games', 'Tabs', 'Browse', 'Refresh', 'Look', 'GameName', 'Shortcut', 'Uninstall', 'Flag') { $ui[$name].IsEnabled = -not $Busy }
    $ui.Main.IsEnabled = $script:mainAllowed -and -not $Busy
    $ui.Log.IsEnabled = (Test-Path -LiteralPath (Join-Path $root 'logs\launcher.log'))
}

function Set-Language([string]$Code) {
    if ($Code -notin 'en', 'pl') { $Code = 'pl' }
    $script:settings.Language = $Code
    $script:T = Read-Json (Join-Path $root "src\lang\$Code.json")
    $ui.FlagImage.Source = $window.FindResource($(if ($Code -eq 'pl') { 'FlagPl' } else { 'FlagEn' }))
    $ui.TabDisc.Header = $T.TabDisc; $ui.TabSteam.Header = $T.TabSteam
    $ui.LabelLook.Text = $T.Look; $ui.LabelFixes.Text = $T.Fixes; $ui.LabelName.Text = $T.Name
    Show-FolderBar
    foreach ($name in 'Browse', 'Refresh', 'CloseOnPlay', 'OpenFolder', 'Log', 'Shortcut', 'Uninstall', 'MouseSpeed') { $ui[$name].Content = $T.$name }
    $ui.Status.Text = if ($script:settings.ImagesFolder) { $T.Ready } else { $T.ChooseFolder }
}

function Show-Error([string]$Text) {
    if ($Text -like 'Unknown game type*') { $Text = $T.Unknown } elseif ($Text -like 'Close the game first*') { $Text = $T.CloseFirst } else { $Text = "$($T.Failed)`n`n$Text" }
    [void][Windows.MessageBox]::Show($window, $Text, 'Odkurzacz-GameDiscDustoff', 'OK', 'Warning')
}

# Runs Install-Game.ps1 or Uninstall-Game.ps1 in the background, so the window keeps working.
function Start-Install([hashtable]$Parameters, [string]$Working, [string]$Done, [string]$Keep, [string]$Script = 'Install-Game.ps1') {
    $script:job = @{ Shell = [powershell]::Create(); Done = $Done; Keep = $Keep }
    [void]$job.Shell.AddCommand((Join-Path $root $Script)).AddParameters($Parameters)
    $ui.Status.Text = $Working; $ui.Progress.Visibility = 'Visible'
    Set-Busy $true
    $job.Handle = $job.Shell.BeginInvoke()
    $jobTimer.Start()
}

function Start-Game {
    $game = $script:entry
    if (-not $game.Steam) {
        $disc = Find-Disc $game
        if (-not $disc) { Show-Details; return }
        if ($disc -ne $game.Config.Iso) {
            $game.Config.Iso = $disc
            $game.Config | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $game.Dir 'game.json') -Encoding UTF8
        }
    }
    $playArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'Start-Game.ps1')`"", '-Name', "`"$($game.Name)`"")
    if ($game.Steam) { $playArgs += '-Steam' }
    $script:play = Start-Process -FilePath "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -PassThru -ArgumentList $playArgs
    if ($script:settings.CloseOnPlay) { $window.Close(); return }
    $ui.Status.Text = $T.Playing -f $game.Name
    Set-Busy $true
    $window.WindowState = 'Minimized'
    $playTimer.Start()
}

function Invoke-Main {
    if (-not $ui.Main.IsEnabled) { return }
    if ($script:entry.Kind -eq 'Game') { Start-Game; return }
    $name = Get-PlainName $ui.GameName.Text
    if (-not $name) { $ui.Status.Text = $T.NameEmpty; return }
    if (Test-Path -LiteralPath (Join-Path $gamesDir $name)) { $ui.Status.Text = $T.NameTaken; return }
    Start-Install @{ Iso = $script:entry.Path; Name = $name } ($T.Installing -f $name) ($T.Installed1 -f $name) $name
}

try {
    $script:settings = [pscustomobject]@{ ImagesFolder = ''; SteamFolder = ''; Language = 'pl'; CloseOnPlay = $false }
    if (Test-Path -LiteralPath $settingsFile) {
        try { $saved = Read-Json $settingsFile; foreach ($p in $saved.PSObject.Properties) { if ($p.Name -in 'ImagesFolder', 'SteamFolder', 'Language', 'CloseOnPlay') { $settings.($p.Name) = $p.Value } } } catch { }
    }
    if ($Language) { $settings.Language = $Language }
    # First start with games already installed: their images show where to look.
    if (-not $settings.ImagesFolder) {
        $settings.ImagesFolder = [string](Get-InstalledGames | Where-Object { $_.Path -and (Test-Path -LiteralPath $_.Path) } | ForEach-Object { Split-Path $_.Path } | Sort-Object Length | Select-Object -First 1)
    }
    if (-not $settings.SteamFolder) { $settings.SteamFolder = [string](Get-SteamFolder) }

    $window = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $root 'src\Launcher.xaml')))
    $ui = @{}
    foreach ($name in 'Tabs', 'TabDisc', 'TabSteam', 'LabelImages', 'Browse', 'Refresh', 'Folder', 'Flag', 'FlagImage', 'Progress', 'Status', 'Games', 'Hint', 'Details', 'CloseOnPlay', 'Main', 'Extras',
        'OpenFolder', 'Log', 'Shortcut', 'Uninstall', 'MouseSpeed', 'GameTitle', 'RowName', 'LabelName', 'GameName', 'RowLook', 'LabelLook', 'Look', 'LabelDisc', 'Disc', 'RowFixes', 'LabelFixes', 'Fixes') { $ui[$name] = $window.FindName($name) }
    $busy = $false; $filling = $false; $mainAllowed = $false; $entry = $null; $job = $null; $play = $null; $images = @(); $scans = @{}

    # Window icon: the same disc as the start program.
    $iconPath = Join-Path $root 'Odkurzacz-GameDiscDustoff.ico'
    if (Test-Path -LiteralPath $iconPath) {
        $decoder = New-Object Windows.Media.Imaging.IconBitmapDecoder ([Uri]$iconPath), 'None', 'OnLoad'
        $window.Icon = $decoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
    }

    $jobTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(200) }
    $jobTimer.Add_Tick({
        $info = $job.Shell.Streams.Information
        if ($info.Count) { $ui.Status.Text = [string]$info[$info.Count - 1] }
        if (-not $job.Handle.IsCompleted) { return }
        $jobTimer.Stop()
        $problem = $null
        try { [void]$job.Shell.EndInvoke($job.Handle) } catch { $problem = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message } }
        $job.Shell.Dispose()
        $ui.Progress.Visibility = 'Collapsed'
        Set-Busy $false
        Update-List $job.Keep
        $ui.Status.Text = if ($problem) { $T.Ready } else { $job.Done }
        if ($problem) { Show-Error $problem }
    })
    $playTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(500) }
    $playTimer.Add_Tick({
        if (-not $play.HasExited) { return }
        $playTimer.Stop()
        Set-Busy $false
        Show-Details
        $ui.Status.Text = $T.Ready
        $window.WindowState = 'Normal'; [void]$window.Activate()
    })

    $ui.Games.Add_SelectionChanged({ Show-Details })
    $ui.Tabs.Add_SelectionChanged({ if (-not $script:fillingTabs) { Update-List '' } })
    $ui.Games.Add_MouseDoubleClick({ if ($ui.Games.SelectedItem -and $ui.Games.SelectedItem.IsMouseOver -and $script:entry.Kind -eq 'Game') { Invoke-Main } })
    $ui.Main.Add_Click({ Invoke-Main })
    $ui.Look.Add_SelectionChanged({
        if ($script:filling -or -not $ui.Look.SelectedItem) { return }
        if ($script:entry.Steam) {
            Set-SteamLook $script:entry.AppId $ui.Look.SelectedItem.Tag
            Update-List $script:entry.Name
            return
        }
        Start-Install @{ Name = $script:entry.Name; Preset = $ui.Look.SelectedItem.Tag; NoShortcut = $true } $T.Applying $T.Ready $script:entry.Name
    })
    $ui.Shortcut.Add_Click({
        if ($script:entry.Steam) {
            $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) "$($script:entry.Name).lnk"))
            $lnk.TargetPath = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"
            $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $root 'Start-Game.ps1')`" -Name `"$($script:entry.Name)`" -Steam"
            $lnk.IconLocation = "$(Join-Path $script:entry.Dir $script:entry.Config.Exe),0"
            $lnk.WindowStyle = 7
            $lnk.WorkingDirectory = $script:entry.Dir
            $lnk.Save()
            $ui.Status.Text = $T.ShortcutDone
            return
        }
        Start-Install @{ Name = $script:entry.Name } $T.Shortcut $T.ShortcutDone $script:entry.Name
    })
    $ui.Uninstall.Add_Click({
        if ($script:entry.Steam) { return }
        $name = $script:entry.Name
        if ([Windows.MessageBox]::Show($window, ($T.UninstallAsk -f $name), 'Odkurzacz-GameDiscDustoff', 'YesNo', 'Question', 'No') -ne 'Yes') { return }
        Start-Install @{ Name = $name } ($T.Uninstalling -f $name) ($T.Uninstalled -f $name) '' 'Uninstall-Game.ps1'
    })
    $ui.OpenFolder.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$($script:entry.Dir)`"" })
    $ui.Log.Add_Click({ Start-Process notepad.exe -ArgumentList "`"$(Join-Path $root 'logs\launcher.log')`"" })
    $ui.CloseOnPlay.IsChecked = [bool]$settings.CloseOnPlay
    $ui.CloseOnPlay.Add_Click({ $script:settings.CloseOnPlay = [bool]$ui.CloseOnPlay.IsChecked; Save-Settings })
    $ui.Browse.Add_Click({
        $steam = $ui.Tabs.SelectedItem -eq $ui.TabSteam
        $dialog = New-Object Windows.Forms.FolderBrowserDialog -Property @{ Description = $(if ($steam) { $T.ChooseSteamFolder } else { $T.ChooseFolder }); SelectedPath = $(if ($steam) { $script:settings.SteamFolder } else { $script:settings.ImagesFolder }); ShowNewFolderButton = $false }
        if ($dialog.ShowDialog() -ne 'OK') { return }
        if ($steam) { $script:settings.SteamFolder = $dialog.SelectedPath } else { $script:settings.ImagesFolder = $dialog.SelectedPath }
        Save-Settings
        $ui.Status.Text = $T.Ready
        Update-List $script:entry.Name
    })
    $ui.Refresh.Add_Click({
        $script:scans = @{}   # a disc that was replaced is looked at again
        Update-List $(if ($script:entry) { $script:entry.Name })
        $ui.Status.Text = $T.Ready
    })
    $menu = New-Object Windows.Controls.ContextMenu
    foreach ($choice in @('pl', 'Polski', 'FlagPl'), @('en', 'English', 'FlagEn')) {
        $picture = New-Object Windows.Controls.Image -Property @{ Source = $window.FindResource($choice[2]); Width = 21; Height = 14; Stretch = 'Fill' }
        $item = New-Object Windows.Controls.MenuItem -Property @{ Header = $choice[1]; Tag = $choice[0]; Icon = $picture }
        $item.Add_Click({ Set-Language $this.Tag; Save-Settings; Update-List $script:entry.Name })
        [void]$menu.Items.Add($item)
    }
    $ui.Flag.Add_Click({ $menu.PlacementTarget = $ui.Flag; $menu.Placement = 'Top'; $menu.IsOpen = $true })
    $ui.MouseSpeed.Add_Click({
        $speed = Restore-PointerSpeed
        $ui.Status.Text = $T.MouseSpeedDone -f $speed
    })
    $window.Add_Closing({ if ($jobTimer.IsEnabled) { $_.Cancel = $true; $ui.Status.Text = $T.Busy } })

    $script:fillingTabs = $true
    Set-Language $settings.Language
    if ($Select -and -not (Get-InstalledGames | Where-Object Name -eq $Select) -and (Get-SteamHeGames $settings.SteamFolder | Where-Object Name -eq $Select)) { $ui.Tabs.SelectedItem = $ui.TabSteam }
    $script:fillingTabs = $false
    Update-List $Select

    if ($Render) {
        $window.WindowStartupLocation = 'Manual'; $window.Left = -6000; $window.ShowInTaskbar = $false; $window.ShowActivated = $false
        $window.Add_ContentRendered({
            $content = $window.Content
            $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$content.ActualWidth), ([int]$content.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
            $back = New-Object Windows.Media.DrawingVisual; $d = $back.RenderOpen()
            $d.DrawRectangle($window.Background, $null, (New-Object Windows.Rect 0, 0, $content.ActualWidth, $content.ActualHeight)); $d.Close()
            $bitmap.Render($back); $bitmap.Render($content)
            $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
            $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
            $stream = [IO.File]::Create($Render); $encoder.Save($stream); $stream.Close()
            $window.Close()
        })
    }
    [void]$window.ShowDialog()
}
catch {
    if ($Render) { throw }
    [void][Windows.MessageBox]::Show("$($_.Exception.Message)`n`n$($_.InvocationInfo.PositionMessage)", 'Odkurzacz-GameDiscDustoff')
}
