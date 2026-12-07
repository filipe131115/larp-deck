Add-Type -AssemblyName PresentationFramework, WindowsBase, System.Windows.Forms

$settings = @{ Game = ''; Channel = 'Automatico'; Profile = 'Series S'; Language = 'pt' }
if (Test-Path -LiteralPath $config) {
    try {
        $saved = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
        foreach ($key in @($settings.Keys)) {
            if ($saved.$key -is [string]) { $settings[$key] = $saved.$key }
        }
    } catch { }
}

$layoutPath = Join-Path $PSScriptRoot 'LarpDeck.xaml'
$layout = [IO.File]::ReadAllText($layoutPath, [Text.Encoding]::UTF8)
$window = [Windows.Markup.XamlReader]::Parse($layout)
$window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri](Join-Path $PSScriptRoot 'art\larp-deck-vice.ico'))
[LarpDeckWindow]::KeepMaximizedInsideWorkArea($window)
$window.FindName('BrandIcon').Source = [Windows.Media.Imaging.BitmapFrame]::Create([uri](Join-Path $PSScriptRoot 'art\larp-deck-mark.png'))
$ui = @{}
foreach ($name in 'Hardware','Channels','Profiles','Route','Game','Browse','Status','Busy','Play','Update','Artwork','ArtTitle','ArtCredit',
    'Settings','MinimizeWindow','CloseWindow','SettingsPanel','SettingsTarget','SettingsFields','SettingsStatus','DismissSettings','SaveGameSettings','ArtFrame',
    'Language','ChannelLabel','ProfileLabel','SeriesSHint','SeriesXHint','GameLabel','PlayLabel','SettingsLabel','AutoChannel','CommunityChannel','ProjectGitHub',
    'ReleaseNews','ReleasesPanel','ReleaseTitle','ReleaseRows','OpenLauncherRelease','RefreshReleases','DismissReleases','SessionPanel','LaunchActions') {
    $ui[$name] = $window.FindName($name)
}
$script:gameFolder = $settings.Game
$strings = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Strings.json')) | ConvertFrom-Json
$ui.Language.SelectedValue = if ($settings.Language -in 'pt','en','es') { $settings.Language } else { 'pt' }
$localArtwork = Join-Path $root 'background.png'

$script:pending = $null
$script:session = $null
$script:lastLog = $null
$script:configuration = $null
$script:updateJob = $null
$script:updateData = $null
$script:updateChecked = $false

function Translate([string]$key) {
    $index = switch ($ui.Language.SelectedItem.Tag) { en { 1 } es { 2 } default { 0 } }
    if ($strings.PSObject.Properties[$key]) { return $strings.$key[$index] }
    return $key
}

function Set-Language {
    foreach ($name in 'ChannelLabel','ProfileLabel','SeriesSHint','SeriesXHint','GameLabel','PlayLabel','SettingsLabel') {
        $ui[$name].Text = Translate $name
    }
    foreach ($name in 'AutoChannel','CommunityChannel','Update','DismissSettings','SaveGameSettings') {
        $ui[$name].Content = Translate $name
    }
    foreach ($name in 'MinimizeWindow','CloseWindow','Settings','Language') {
        $label = Translate $(if ($name -eq 'Settings') { 'SettingsLabel' } else { $name })
        $ui[$name].ToolTip = $label
        [Windows.Automation.AutomationProperties]::SetName($ui[$name], $label)
    }
    [Windows.Automation.AutomationProperties]::SetName($ui.Game, (Translate 'GameLabel'))
    $ui.Hardware.Text = if ($gpus.Count) { $gpus -join '  /  ' } else { Translate 'NoGpu' }
    $ui.Hardware.ToolTip = $ui.Hardware.Text
    $ui.ArtTitle.Text = Translate 'ArtTitle'
    $ui.ArtCredit.Text = Translate 'OriginalArt'
    Show-GameFolder
    Show-RunnerStatus
    Show-ReleaseNews
    if ($script:pending) { $ui.Status.Text = Translate 'Downloading' }
}

function Get-SelectedTag($group) {
    foreach ($choice in $group.Children) {
        if ($choice.IsChecked) { return [string]$choice.Tag }
    }
}

function Restore-Choice($group, [string]$tag) {
    $choice = $group.Children | Where-Object Tag -eq $tag | Select-Object -First 1
    if (!$choice) { $choice = $group.Children[0] }
    $choice.IsChecked = $true
}

function Get-Channel {
    $channel = Get-SelectedTag $ui.Channels
    if ($channel -eq 'Automatico') { return $auto }
    return $channel
}

function Save-Settings {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $current = @{
        Game = $script:gameFolder
        Channel = Get-SelectedTag $ui.Channels
        Profile = Get-SelectedTag $ui.Profiles
        Language = [string]$ui.Language.SelectedValue
    }
    $current | ConvertTo-Json | Set-Content -LiteralPath $config -Encoding UTF8
}

function Test-GameFolder([string]$path) {
    return [bool]($path -and [IO.Path]::IsPathRooted($path) -and
        (Test-Path -LiteralPath (Join-Path $path 'game_scarlett_master.exe') -PathType Leaf))
}

function Show-GameFolder {
    $valid = Test-GameFolder $script:gameFolder
    $ui.Game.Text = if ($valid) { "✓ $(Translate 'FolderReady')" }
        elseif ($script:gameFolder) { Translate 'FolderUnavailable' }
        else { Translate 'NoFolder' }
    $ui.Game.Foreground = if ($valid) { [Windows.Media.BrushConverter]::new().ConvertFromString('#ACE4BD') }
        else { $window.FindResource('TextMuted') }
    $ui.Game.ToolTip = if ($script:gameFolder) { $script:gameFolder }
    $ui.Browse.Content = if ($script:gameFolder) { Translate 'ChangeFolder' } else { Translate 'Browse' }
    $ui.Browse.ToolTip = $ui.Game.ToolTip
}

function Select-GameFolder {
    $dialog = [Windows.Forms.FolderBrowserDialog]::new()
    $dialog.Description = Translate 'SelectFolder'
    try {
        if ($script:gameFolder -and (Test-Path -LiteralPath $script:gameFolder -PathType Container)) {
            $dialog.SelectedPath = $script:gameFolder
        }
        if ($dialog.ShowDialog() -ne 'OK') { return }
        if (!(Test-GameFolder $dialog.SelectedPath)) {
            $ui.Status.Text = Translate 'SelectFolder'
            return
        }
        $script:gameFolder = $dialog.SelectedPath
        Save-Settings
        Show-GameFolder
        Show-RunnerStatus
    } catch { $ui.Status.Text = $_.Exception.Message }
    finally { $dialog.Dispose() }
}

function Add-ReleaseRow([string]$label, [string]$installed, [string]$available, [bool]$hasUpdate) {
    $group = [Windows.Controls.StackPanel]::new()
    $group.Margin = '0,4,0,15'
    $title = [Windows.Controls.TextBlock]::new()
    $title.Text = $label
    $title.FontSize = 15
    $title.FontWeight = 'SemiBold'
    $message = [Windows.Controls.TextBlock]::new()
    $message.Margin = '0,4,0,0'
    $message.TextWrapping = 'Wrap'
    $message.Foreground = $window.FindResource($(if ($hasUpdate) { 'TextAccent' } else { 'TextMuted' }))
    $message.Text = if (!$script:updateChecked -or $script:updateJob) { Translate 'CheckingUpdates' }
        elseif (!$available) { Translate 'CheckFailed' }
        elseif (!$installed) { (Translate 'NotInstalled') -f $available }
        elseif ($hasUpdate) { (Translate 'NewVersion') -f $installed,$available }
        else { (Translate 'CurrentVersion') -f $installed }
    [void]$group.Children.Add($title)
    [void]$group.Children.Add($message)
    [void]$ui.ReleaseRows.Children.Add($group)
}

function Show-ReleaseNews {
    $ui.ReleaseTitle.Text = Translate 'Updates'
    $ui.OpenLauncherRelease.Content = Translate 'GetLauncher'
    $ui.RefreshReleases.Content = Translate 'Recheck'
    $ui.DismissReleases.Content = Translate 'DismissSettings'
    $ui.RefreshReleases.IsEnabled = !$script:updateJob
    $ui.ReleaseRows.Children.Clear()
    $available = $script:updateData.Launcher
    $launcherUpdate = $available -and ([version]$available -gt $launcherVersion)
    $ui.OpenLauncherRelease.Visibility = if ($launcherUpdate) { 'Visible' } else { 'Collapsed' }
    $count = [int][bool]$launcherUpdate
    $seen = [int][bool]$available
    $launcherTag = if ($available) { "v$available" }
    Add-ReleaseRow 'Larp Deck' "v$launcherVersion" $launcherTag $launcherUpdate
    foreach ($channel in $sources.Keys) {
        $installed = Get-RunnerTag $channel
        $available = if ($script:updateData) { $script:updateData.Runners[$channel] }
        $hasUpdate = $installed -and $available -and ($installed -ne $available)
        if ($hasUpdate) { $count++ }
        if ($available) { $seen++ }
        $label = if ($channel -eq 'AMD comunitario') { Translate 'CommunityChannel' } else { $channel }
        Add-ReleaseRow "Larp · $label" $installed $available $hasUpdate
    }
    $heading = Translate 'Updates'
    $ui.ReleaseNews.Content = if ($script:updateJob -or !$script:updateChecked) { "$heading …" }
        elseif ($count) { "$heading ($count)" }
        elseif ($seen -eq 4) { "$heading ✓" }
        else { "$heading !" }
    $ui.ReleaseNews.ToolTip = if ($script:updateJob) { Translate 'CheckingUpdates' }
}

function Start-UpdateCheck {
    if ($script:updateJob) { return }
    try {
        $backend = Join-Path $PSScriptRoot 'LarpDeck.ps1'
        $script:updateJob = Start-Job -ArgumentList $backend -ScriptBlock {
            param($scriptPath)
            & $scriptPath -CheckUpdates
        }
    } catch {
        $script:updateData = $null
        $script:updateChecked = $true
    }
    Show-ReleaseNews
}

function Show-Artwork {
    $custom = Test-Path -LiteralPath $localArtwork -PathType Leaf
    $artPath = if ($custom) { $localArtwork } else { Join-Path $PSScriptRoot 'art\vice-city-night.png' }
    $bitmap = [Windows.Media.Imaging.BitmapImage]::new()
    $bitmap.BeginInit()
    $bitmap.CacheOption = 'OnLoad'
    $bitmap.UriSource = [uri]$artPath
    $bitmap.EndInit()
    $brush = [Windows.Media.ImageBrush]::new($bitmap)
    $brush.Stretch = 'UniformToFill'
    $brush.AlignmentX = if ($custom) { 'Center' } else { 'Right' }
    if ($custom) { $brush.AlignmentY = 'Top' }
    $ui.Artwork.Background = $brush
    if ($custom) {
        $ui.ArtTitle.Visibility = 'Collapsed'
        $ui.ArtCredit.Visibility = 'Collapsed'
        $window.FindName('ArtworkShade').Visibility = 'Collapsed'
    }
}

function Show-RunnerStatus {
    $channel = Get-Channel
    $ui.Update.IsEnabled = [bool]($channel -and !$script:pending)
    if ($ui.SettingsPanel.Visibility -eq 'Visible') { Open-GameSettings }
    if (!$channel) {
        $ui.Route.Text = Translate 'Choose'
        $ui.Status.Text = ''
        return
    }
    $label = if ($channel -eq 'AMD comunitario') { Translate 'CommunityChannel' } else { $channel }
    $ui.Route.Text = if ((Get-SelectedTag $ui.Channels) -eq 'Automatico') { "$(Translate 'AutoChannel') → $label" } else { $label }
    $version = Get-RunnerTag $channel
    $available = if ($script:updateData) { $script:updateData.Runners[$channel] }
    if ($version) {
        $ui.Status.Text = if ($available -and $available -ne $version) { (Translate 'NewVersion') -f $version,$available }
            else { (Translate 'Installed') -f $version }
    } else {
        $ui.Status.Text = Translate 'ToInstall'
    }
}

function Read-IniValues([string]$path) {
    $values = @{}
    if (Test-Path -LiteralPath $path) {
        foreach ($line in [IO.File]::ReadAllLines($path)) {
            if ($line -match '^\s*([\w_]+)\s*=\s*([^;#]+)') { $values[$Matches[1]] = $Matches[2].Trim() }
        }
    }
    return $values
}

function Update-IniValues([string]$path, [hashtable]$values, [string]$section) {
    if (!$values.Count) { return }
    $lines = [Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $path) { $lines.AddRange([IO.File]::ReadAllLines($path)) }
    foreach ($key in $values.Keys) {
        $pattern = '^(\s*' + [regex]::Escape($key) + '\s*=\s*)[^;#]*?(\s*(?:[;#].*)?)$'
        $replacement = $values[$key]
        $found = $false
        for ($index = 0; $index -lt $lines.Count; $index++) {
            if ($lines[$index] -match $pattern) {
                $lines[$index] = $Matches[1] + $replacement + $Matches[2]
                $found = $true
            }
        }
        if ($found) { continue }
        if ($section) {
            $sectionAt = $lines.IndexOf("[$section]")
            if ($sectionAt -lt 0) {
                $lines.Add("[$section]")
                $sectionAt = $lines.Count - 1
            }
            $lines.Insert($sectionAt + 1, "$key = $replacement")
        } else {
            $lines.Add("$key = $replacement")
        }
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
    $temporary = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllLines($temporary, $lines, [Text.UTF8Encoding]::new($false))
        if (Test-Path -LiteralPath $path) {
            [IO.File]::Replace($temporary, $path, [NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $path)
        }
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
    }
}

function Add-GameSetting($key, $caption, $target, $fallback, [string[]]$choices) {
    $current = $script:configuration[$target][$key]
    if (!$current) { $current = $fallback }
    $label = [Windows.Controls.TextBlock]::new()
    $label.Text = $caption
    $label.TextWrapping = 'Wrap'
    $label.VerticalAlignment = 'Center'
    $label.Margin = '0,0,16,0'
    $row = [Windows.Controls.Grid]::new()
    $row.Margin = '0,0,0,10'
    $left = [Windows.Controls.ColumnDefinition]::new()
    $left.Width = [Windows.GridLength]::new(3,'Star')
    $right = [Windows.Controls.ColumnDefinition]::new()
    $right.Width = [Windows.GridLength]::new(2,'Star')
    $row.ColumnDefinitions.Add($left)
    $row.ColumnDefinitions.Add($right)
    [void]$row.Children.Add($label)
    if ($choices.Count) {
        $inputControl = [Windows.Controls.ComboBox]::new()
        $inputControl.Style = $window.FindResource('SettingChoice')
        $inputControl.SelectedValuePath = 'Tag'
        if ($current -notin $choices) { $choices += $current }
        foreach ($item in $choices) {
            $option = [Windows.Controls.ComboBoxItem]::new()
            $option.Tag = $item
            $option.Content = Translate $item
            [void]$inputControl.Items.Add($option)
        }
        $inputControl.SelectedValue = $current
    } else {
        $inputControl = [Windows.Controls.TextBox]::new()
        $inputControl.Style = $window.FindResource('SettingText')
        $inputControl.VerticalContentAlignment = 'Center'
        $inputControl.Padding = '8,0'
        $inputControl.Text = $current
    }
    [Windows.Automation.AutomationProperties]::SetName($inputControl, $caption)
    $inputControl.Height = 36
    $inputControl.MinWidth = 115
    [Windows.Controls.Grid]::SetColumn($inputControl, 1)
    [void]$row.Children.Add($inputControl)
    [void]$ui.SettingsFields.Children.Add($row)
    $script:configuration.Fields[$key] = @{ Control = $inputControl; Before = $current; Target = $target }
}

function Open-GameSettings {
    $channel = Get-Channel
    $runner = if ($channel) { Get-Runner $channel }
    $ui.SettingsPanel.Visibility = 'Visible'
    $ui.SettingsFields.Children.Clear()
    $ui.SettingsTarget.Text = [string]$runner
    $ui.SaveGameSettings.IsEnabled = [bool]$runner
    $script:configuration = $null
    if (!$runner) {
        $ui.SettingsStatus.Text = Translate 'ConfigureFirst'
        return
    }
    $optionsPath = Join-Path $runner 'options.ini'
    $picturePath = Join-Path $runner 'data\7952987A\settings.ini'
    $options = Read-IniValues $optionsPath
    $picture = Read-IniValues $picturePath
    $script:configuration = @{ OptionsPath = $optionsPath; PicturePath = $picturePath; Options = $options; Picture = $picture; Fields = @{} }
    $launchCode = [IO.File]::ReadAllText((Join-Path $runner 'bin\launch.ps1'))
    $frameDefault = $launchCode -match "frame_rate\s*=\s*'default'"
    $frameChoices = @('30','40','60')
    if ($frameDefault) { $frameChoices = @('default') + $frameChoices }
    Add-GameSetting 'frame_rate' (Translate 'FPS') 'Options' $(if ($frameDefault) { 'default' } else { '60' }) $frameChoices
    Add-GameSetting 'stream_budget' (Translate 'Budget') 'Options' 'default'
    $upstreamLauncher = Join-Path $runner 'bin\launcher.ps1'
    if ((Test-Path -LiteralPath $upstreamLauncher -PathType Leaf) -and
        [IO.File]::ReadAllText($upstreamLauncher).Contains('data\7952987A\settings.ini')) {
        Add-GameSetting 'resolution' (Translate 'Resolution') 'Picture' 'default' @('default','1920x1080','2560x1440','3840x2160','1664x936','1280x720')
        Add-GameSetting 'borderless' (Translate 'Borderless') 'Picture' 'default' @('default','on','off')
        Add-GameSetting 'upscaler' (Translate 'Upscaler') 'Picture' 'default' @('default','fsr','dlss','off')
        Add-GameSetting 'upscaler_mode' (Translate 'Mode') 'Picture' 'default' @('default','native','quality','balanced','performance','ultra performance')
    }
    if ($launchCode -match 'darner_mouse\s*=') {
        Add-GameSetting 'darner_mouse' (Translate 'Mouse') 'Options' 'default' @('default','on','off')
    }
    if ($launchCode -match 'gpu_debug\s*=') {
        Add-GameSetting 'gpu_debug' (Translate 'GpuDebug') 'Options' 'on' @('on','off')
    }
    if ($launchCode -match 'heap_first_lane\s*=') {
        Add-GameSetting 'heap_first_lane' (Translate 'RxFix') 'Options' 'default' @('default','on','off')
    }
    $ui.SettingsStatus.Text = Translate 'NextLaunch'
}

function Save-GameSettings {
    try {
        Assert-GameClosed
        $changes = @{ Options = @{}; Picture = @{} }
        foreach ($key in $script:configuration.Fields.Keys) {
            $field = $script:configuration.Fields[$key]
            $value = if ($field.Control -is [Windows.Controls.ComboBox]) { $field.Control.SelectedValue } else { $field.Control.Text.Trim() }
            if ($value -eq $field.Before) { continue }
            if ($key -eq 'stream_budget' -and $value -notmatch '^(default|[1-9][0-9]{0,6})$') {
                throw (Translate 'InvalidBudget')
            }
            $changes[$field.Target][$key] = $value
        }
        Update-IniValues $script:configuration.OptionsPath $changes.Options
        Update-IniValues $script:configuration.PicturePath $changes.Picture 'picture'
        Open-GameSettings
        $ui.SettingsStatus.Text = Translate 'Saved'
    } catch { $ui.SettingsStatus.Text = $_.Exception.Message }
}

function Assert-GameClosed {
    if (($script:session -and !$script:session.HasExited) -or
        (Get-Process -Name 'larp','game_scarlett_master' -ErrorAction SilentlyContinue)) {
        throw (Translate 'GameRunning')
    }
}

function Start-Game($runner, $request) {
    Assert-GameClosed
    [IO.File]::WriteAllText((Join-Path $runner 'game-dir.txt'), $request.Folder, [Text.UTF8Encoding]::new($true))
    $arguments = '-NoProfile -ExecutionPolicy RemoteSigned -File "' + (Join-Path $runner 'bin\launch.ps1') + '"'
    if ($request.Profile -eq 'Series S') { $arguments += ' -SeriesS' }
    $powershell = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $script:session = Start-Process -FilePath $powershell -ArgumentList $arguments -WorkingDirectory $runner -WindowStyle Hidden -PassThru
    $script:lastLog = Join-Path $runner 'logs\play.log'
    $ui.Status.Text = (Translate 'Starting') -f $request.Profile
}

function Set-Busy([bool]$busy) {
    $ui.Busy.Visibility = if ($busy) { 'Visible' } else { 'Hidden' }
    foreach ($name in 'Channels','Profiles','Browse','Play','Settings','SaveGameSettings') {
        $ui[$name].IsEnabled = !$busy
    }
    $ui.Update.IsEnabled = !$busy -and [bool](Get-Channel)
    $ui.Language.IsEnabled = !$busy
}

function Invoke-Launcher([bool]$launch) {
    try {
        Assert-GameClosed
        $channel = Get-Channel
        if (!$channel) { throw (Translate 'Choose') }
        $folder = $script:gameFolder
        if ($launch -and !(Test-GameFolder $folder)) {
            throw (Translate 'SelectFolder')
        }
        Save-Settings
        $request = @{ Folder = $folder; Profile = Get-SelectedTag $ui.Profiles; Launch = $launch }
        $runner = Get-Runner $channel
        if ($runner -and $launch) {
            Start-Game $runner $request
            return
        }
        $ui.Status.Text = Translate 'Downloading'
        Set-Busy $true
        $backend = Join-Path $PSScriptRoot 'LarpDeck.ps1'
        $job = Start-Job -ArgumentList $backend,$channel -ScriptBlock {
            param($scriptPath, $selectedChannel)
            & $scriptPath -InstallChannel $selectedChannel
        }
        $script:pending = @{ Job = $job; Request = $request }
    } catch {
        Set-Busy $false
        $ui.Status.Text = $_.Exception.Message
    }
}

Restore-Choice $ui.Channels $settings.Channel
Restore-Choice $ui.Profiles $settings.Profile
Show-Artwork
Set-Language
$ui.Language.Add_SelectionChanged({ Set-Language })

foreach ($choice in $ui.Channels.Children) {
    $choice.Add_Checked({ Show-RunnerStatus })
}
$ui.Browse.Add_Click({ Select-GameFolder })
$ui.Update.Add_Click({ Invoke-Launcher $false })
$ui.Play.Add_Click({ Invoke-Launcher $true })
$ui.ProjectGitHub.Add_Click({ Start-Process $projectUrl })
$ui.ReleaseNews.Add_Click({
    if ($ui.ReleasesPanel.Visibility -eq 'Visible') { $ui.ReleasesPanel.Visibility = 'Collapsed'; return }
    $ui.SettingsPanel.Visibility = 'Collapsed'
    $ui.ReleasesPanel.Visibility = 'Visible'
    Show-ReleaseNews
})
$ui.DismissReleases.Add_Click({ $ui.ReleasesPanel.Visibility = 'Collapsed' })
$ui.RefreshReleases.Add_Click({ Start-UpdateCheck })
$ui.OpenLauncherRelease.Add_Click({ Start-Process "$projectUrl/releases/latest" })
$ui.Settings.Add_Click({
    if ($ui.SettingsPanel.Visibility -eq 'Visible') { $ui.SettingsPanel.Visibility = 'Collapsed' }
    else {
        $ui.ReleasesPanel.Visibility = 'Collapsed'
        try { Open-GameSettings } catch { $ui.SettingsStatus.Text = $_.Exception.Message }
    }
})
$ui.DismissSettings.Add_Click({ $ui.SettingsPanel.Visibility = 'Collapsed' })
$ui.SaveGameSettings.Add_Click({ Save-GameSettings })
$ui.MinimizeWindow.Add_Click({ $window.WindowState = 'Minimized' })
$ui.CloseWindow.Add_Click({ $window.Close() })
$window.Add_PreviewKeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.Key -eq 'F11' -and !$eventArgs.IsRepeat) {
        $window.WindowState = if ($window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }
        $eventArgs.Handled = $true
    }
})
$window.Add_SizeChanged({
    $ui.SessionPanel.Width = [Math]::Min(690, [Math]::Max(478, $window.ActualWidth * 0.49))
    $ui.SessionPanel.MinHeight = if ($window.ActualHeight -ge 900) { 392 } else { 298 }
    $ui.LaunchActions.Margin = [Windows.Thickness]::new(0, 0, 34, $window.ActualHeight * 0.24)
})
$ui.ArtFrame.Add_SizeChanged({
    param($sender, $eventArgs)
    $bounds = [Windows.Rect]::new(0, 0, $sender.ActualWidth, $sender.ActualHeight)
    $sender.Clip = [Windows.Media.RectangleGeometry]::new($bounds, 13, 13)
})
$window.Add_ContentRendered({ Start-UpdateCheck })
$window.Add_Closing({
    param($sender, $eventArgs)
    if ($script:pending) {
        $eventArgs.Cancel = $true
        $ui.Status.Text = Translate 'WaitClose'
        return
    }
    try { Save-Settings } catch { }
})

$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(450)
$timer.Add_Tick({
    if ($script:updateJob -and $script:updateJob.State -notin 'NotStarted','Running') {
        try { $script:updateData = Receive-Job -Job $script:updateJob -ErrorAction Stop }
        catch { $script:updateData = $null }
        finally {
            Remove-Job -Job $script:updateJob -Force
            $script:updateJob = $null
            $script:updateChecked = $true
        }
        Show-ReleaseNews
        if (!$script:pending -and !$script:session -and $ui.SettingsPanel.Visibility -ne 'Visible') { Show-RunnerStatus }
    }
    if ($script:session -and $script:session.HasExited) {
        $ui.Status.Text = (Translate 'Ended') -f $script:session.ExitCode
        $ui.Status.ToolTip = $script:lastLog
        $script:session.Dispose()
        $script:session = $null
    }
    if (!$script:pending -or $script:pending.Job.State -in 'NotStarted','Running') { return }
    $operation = $script:pending
    $script:pending = $null
    try {
        $result = Receive-Job -Job $operation.Job -ErrorAction Stop
        if (!$result.Runner) { throw (Translate 'NoRunner') }
        $ui.Status.Text = (Translate 'Installed') -f $result.Version
        Show-ReleaseNews
        if ($ui.SettingsPanel.Visibility -eq 'Visible') { Open-GameSettings }
        if ($operation.Request.Launch) { Start-Game $result.Runner $operation.Request }
    } catch {
        $ui.Status.Text = $_.Exception.Message
    } finally {
        Remove-Job -Job $operation.Job -Force
        Set-Busy $false
    }
})
$timer.Start()
try { [void]$window.ShowDialog() } finally {
    $timer.Stop()
    if ($script:updateJob) { Remove-Job -Job $script:updateJob -Force }
}
