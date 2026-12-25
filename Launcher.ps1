<#
.SYNOPSIS
  The window of Odkurzacz-GameDiscDustoff: install games from their disc images, choose how they look, and play them.
  Start it with Odkurzacz-GameDiscDustoff.cmd.
.PARAMETER Render
  Only draws the window into this PNG file (for testing). -Select picks a game, -Language en or pl.
#>
param([string]$Render, [string]$Select, [string]$Language)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing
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

function Update-List([string]$Keep) {
    $script:images = @(Get-Images)
    $games = @(Get-InstalledGames)
    $used = @($games | ForEach-Object { Find-Disc $_ })
    $free = @($script:images | Where-Object { $used -notcontains $_.FullName })
    $ui.Games.Items.Clear()
    if ($games) { Add-Header $T.Installed; foreach ($g in $games) { Add-Entry $g } }
    if ($free) {
        Add-Header $T.NotInstalled
        foreach ($f in $free) {
            $kind = if ($f.Extension -eq '.iso') { 'Image' } else { 'Packed' }
            Add-Entry ([pscustomobject]@{ Kind = $kind; Name = $f.BaseName; Path = $f.FullName })
        }
    }
    if (-not $games -and -not $free) { Add-Header $T.NoGames }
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
    @($scan.Publisher, $kind) -ne $null -join ', '
}

function Show-Details {
    $entry = if ($ui.Games.SelectedItem) { $ui.Games.SelectedItem.Tag }
    $script:entry = $entry
    $ui.Details.Visibility = if ($entry) { 'Visible' } else { 'Collapsed' }
    $ui.Hint.Text = if ($entry) { '' } elseif ($script:settings.ImagesFolder) { $T.ChooseGame } else { $T.ChooseFolder }
    if (-not $entry) { return }
    $isGame = $entry.Kind -eq 'Game'
    $ui.GameTitle.Text = $entry.Name
    foreach ($row in 'RowLook', 'RowFixes', 'Extras', 'CloseOnPlay') { $ui[$row].Visibility = if ($isGame) { 'Visible' } else { 'Collapsed' } }
    $ui.RowName.Visibility = if ($entry.Kind -eq 'Image') { 'Visible' } else { 'Collapsed' }
    $ui.LabelDisc.Text = if ($isGame) { $T.Disc } else { $T.File }
    if ($isGame) {
        $disc = Find-Disc $entry
        $ui.Disc.Text = if ($disc) { $T.DiscFound } else { $T.DiscMissing }
        $ui.Disc.ToolTip = $disc
        $ui.Fixes.Text = $T.(Get-FixState $entry)
        $ui.Main.Content = $T.Play
        $script:mainAllowed = [bool]$disc
        $script:filling = $true
        $ui.Look.Items.Clear()
        $looks = $looksOf[(Get-GameScaler $entry.Config)]
        $now = Get-GamePreset $entry.Config $entry.Dir
        foreach ($look in $looks) {
            $item = New-Object Windows.Controls.ComboBoxItem -Property @{ Content = $T.$look; Tag = $look }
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
}

function Set-Busy([bool]$Busy) {
    $script:busy = $Busy
    foreach ($name in 'Games', 'Browse', 'Look', 'GameName', 'Shortcut', 'Uninstall', 'Flag') { $ui[$name].IsEnabled = -not $Busy }
    $ui.Main.IsEnabled = $script:mainAllowed -and -not $Busy
    $ui.Log.IsEnabled = (Test-Path -LiteralPath (Join-Path $root 'logs\launcher.log'))
}

function Set-Language([string]$Code) {
    if ($Code -notin 'en', 'pl') { $Code = 'pl' }
    $script:settings.Language = $Code
    $script:T = Read-Json (Join-Path $root "src\lang\$Code.json")
    $ui.FlagImage.Source = $window.FindResource($(if ($Code -eq 'pl') { 'FlagPl' } else { 'FlagEn' }))
    $ui.LabelImages.Text = $T.Images; $ui.LabelLook.Text = $T.Look; $ui.LabelFixes.Text = $T.Fixes; $ui.LabelName.Text = $T.Name
    foreach ($name in 'Browse', 'CloseOnPlay', 'OpenFolder', 'Log', 'Shortcut', 'Uninstall') { $ui[$name].Content = $T.$name }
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
    $disc = Find-Disc $game
    if (-not $disc) { Show-Details; return }
    if ($disc -ne $game.Config.Iso) {
        $game.Config.Iso = $disc
        $game.Config | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $game.Dir 'game.json') -Encoding UTF8
    }
    $script:play = Start-Process -FilePath "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'Start-Game.ps1')`"", '-Name', "`"$($game.Name)`"")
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
    $script:settings = [pscustomobject]@{ ImagesFolder = ''; Language = 'pl'; CloseOnPlay = $false }
    if (Test-Path -LiteralPath $settingsFile) {
        try { $saved = Read-Json $settingsFile; foreach ($p in $saved.PSObject.Properties) { if ($p.Name -in 'ImagesFolder', 'Language', 'CloseOnPlay') { $settings.($p.Name) = $p.Value } } } catch { }
    }
    if ($Language) { $settings.Language = $Language }
    # First start with games already installed: their images show where to look.
    if (-not $settings.ImagesFolder) {
        $settings.ImagesFolder = [string](Get-InstalledGames | Where-Object { $_.Path -and (Test-Path -LiteralPath $_.Path) } | ForEach-Object { Split-Path $_.Path } | Sort-Object Length | Select-Object -First 1)
    }

    $window = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $root 'src\Launcher.xaml')))
    $ui = @{}
    foreach ($name in 'LabelImages', 'Browse', 'Folder', 'Flag', 'FlagImage', 'Progress', 'Status', 'Games', 'Hint', 'Details', 'CloseOnPlay', 'Main', 'Extras',
        'OpenFolder', 'Log', 'Shortcut', 'Uninstall', 'GameTitle', 'RowName', 'LabelName', 'GameName', 'RowLook', 'LabelLook', 'Look', 'LabelDisc', 'Disc', 'RowFixes', 'LabelFixes', 'Fixes') { $ui[$name] = $window.FindName($name) }
    $busy = $false; $filling = $false; $mainAllowed = $false; $entry = $null; $job = $null; $play = $null; $images = @(); $scans = @{}

    # Window icon: a disc.
    $visual = New-Object Windows.Media.DrawingVisual
    $dc = $visual.RenderOpen(); $c = New-Object Windows.Point 32, 32; $brushes = [Windows.Media.BrushConverter]::new()
    $dc.DrawEllipse($brushes.ConvertFromString('#C8502B'), $null, $c, 31, 31)
    $dc.DrawEllipse($brushes.ConvertFromString('#F4F1EA'), $null, $c, 13, 13)
    $dc.DrawEllipse($brushes.ConvertFromString('#C8502B'), $null, $c, 5, 5); $dc.Close()
    $icon = New-Object Windows.Media.Imaging.RenderTargetBitmap 64, 64, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $icon.Render($visual); $window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create($icon)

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
    $ui.Games.Add_MouseDoubleClick({ if ($ui.Games.SelectedItem -and $ui.Games.SelectedItem.IsMouseOver -and $script:entry.Kind -eq 'Game') { Invoke-Main } })
    $ui.Main.Add_Click({ Invoke-Main })
    $ui.Look.Add_SelectionChanged({
        if ($script:filling -or -not $ui.Look.SelectedItem) { return }
        Start-Install @{ Name = $script:entry.Name; Preset = $ui.Look.SelectedItem.Tag; NoShortcut = $true } $T.Applying $T.Ready $script:entry.Name
    })
    $ui.Shortcut.Add_Click({ Start-Install @{ Name = $script:entry.Name } $T.Shortcut $T.ShortcutDone $script:entry.Name })
    $ui.Uninstall.Add_Click({
        $name = $script:entry.Name
        if ([Windows.MessageBox]::Show($window, ($T.UninstallAsk -f $name), 'Odkurzacz-GameDiscDustoff', 'YesNo', 'Question', 'No') -ne 'Yes') { return }
        Start-Install @{ Name = $name } ($T.Uninstalling -f $name) ($T.Uninstalled -f $name) '' 'Uninstall-Game.ps1'
    })
    $ui.OpenFolder.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$($script:entry.Dir)`"" })
    $ui.Log.Add_Click({ Start-Process notepad.exe -ArgumentList "`"$(Join-Path $root 'logs\launcher.log')`"" })
    $ui.CloseOnPlay.IsChecked = [bool]$settings.CloseOnPlay
    $ui.CloseOnPlay.Add_Click({ $script:settings.CloseOnPlay = [bool]$ui.CloseOnPlay.IsChecked; Save-Settings })
    $ui.Browse.Add_Click({
        $dialog = New-Object Windows.Forms.FolderBrowserDialog -Property @{ Description = $T.ChooseFolder; SelectedPath = $script:settings.ImagesFolder; ShowNewFolderButton = $false }
        if ($dialog.ShowDialog() -ne 'OK') { return }
        $script:settings.ImagesFolder = $dialog.SelectedPath; Save-Settings
        $ui.Folder.Text = $dialog.SelectedPath; $ui.Status.Text = $T.Ready
        Update-List $script:entry.Name
    })
    $menu = New-Object Windows.Controls.ContextMenu
    foreach ($choice in @('pl', 'Polski', 'FlagPl'), @('en', 'English', 'FlagEn')) {
        $picture = New-Object Windows.Controls.Image -Property @{ Source = $window.FindResource($choice[2]); Width = 21; Height = 14; Stretch = 'Fill' }
        $item = New-Object Windows.Controls.MenuItem -Property @{ Header = $choice[1]; Tag = $choice[0]; Icon = $picture }
        $item.Add_Click({ Set-Language $this.Tag; Save-Settings; Update-List $script:entry.Name })
        [void]$menu.Items.Add($item)
    }
    $ui.Flag.Add_Click({ $menu.PlacementTarget = $ui.Flag; $menu.Placement = 'Top'; $menu.IsOpen = $true })
    $window.Add_Closing({ if ($jobTimer.IsEnabled) { $_.Cancel = $true; $ui.Status.Text = $T.Busy } })

    Set-Language $settings.Language
    $ui.Folder.Text = $settings.ImagesFolder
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
