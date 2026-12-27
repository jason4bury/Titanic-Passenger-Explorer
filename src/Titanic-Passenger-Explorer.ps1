<#
.SYNOPSIS
    Titanic Passenger Explorer - Look up the 1,309 passengers of RMS Titanic: who they were, where they boarded and whether they survived.

.DESCRIPTION
    PowerShell/WPF tool for exploring the passenger list of RMS Titanic.

    The passenger list comes built in (data\titanic3.csv: 1,309 passengers, no crew). Find anyone by
    name, ticket, cabin, home or lifeboat, or by surname alone (married women by their maiden name too);
    narrow the list by class, port, lifeboat, survived or lost, women or men and age, or tick Only show
    people (with a picture, body recovered, Wikipedia page, cabin known); and see each
    passenger's class, age, ticket and fare (in pounds and in old money), cabin, family aboard, the
    people on the same ticket, and what happened to them. Stats shows who survived as simple bars.
    Star anyone and keep notes on them. Export what's shown as a spreadsheet. No internet needed.

    Project layout (house style):
        <project>\Source\               the git repo (this script is in Source\src\)
        <project>\Source\assets\        icon (.ico) and logo (.png)
        <project>\Source\data\          the passenger list (titanic3.csv; not under the MIT licence, see README)
        <project>\Builds\               "Titanic Passenger Explorer v<version>\" release folders, their zips and
                                        "Titanic Passenger Explorer.lnk", made by Build.cmd (no exe)
    Settings and notes: %APPDATA%\Titanic Passenger Explorer

.NOTES
    Author:    Jason Rhodes
    Copyright: (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
    Data:      titanic3 from http://hbiostat.org/data courtesy of the Vanderbilt University Department of
               Biostatistics (see README, "Data credit"). It isn't covered by the MIT licence.
    Version:   see $script:AppVersion below and CHANGELOG.md
    Runs in Windows PowerShell 5.1 on an STA thread (WPF needs it).
#>

#Requires -Version 5.1

$ErrorActionPreference = 'Stop'

# The version lives here and in CHANGELOG.md; Build.cmd stops if they disagree.
# Two-digit minor: 1.00, 1.01 ... 1.10. The release folder is "Titanic Passenger Explorer v<version>".
$script:AppName     = 'Titanic Passenger Explorer'
$script:AppVersion  = '1.06'
$script:Description = 'PowerShell/WPF tool for exploring the passenger list of RMS Titanic'
$script:Copyright   = 'Copyright (c) 2026 Jason Rhodes'
$script:RepoUrl     = 'https://github.com/jason4bury/Titanic-Passenger-Explorer'
$script:IsPrivate   = $false   # private tools keep their data in <project>\Data, inside the vault
$script:AppId       = 'jason4bury.Titanic-Passenger-Explorer'   # taskbar ID; the shortcut made by New-TitanicPassengerExplorerShortcut.ps1 uses the same one

# ---------------------------------------------------------------------------
#  Where is everything? No exe: this script runs from Source\src\ (while
#  developing) or from a release folder, Builds\Titanic Passenger Explorer v<version>\ (or
#  wherever the release zip was unpacked), with assets\ beside it.
# ---------------------------------------------------------------------------
# WPF needs an STA thread. Started any other way, restart in Windows PowerShell with -STA.
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    return
}

# One taskbar button with the tool's own icon (not PowerShell's), and pinning it pins the tool.
try {
    Add-Type -Namespace 'HomeTool' -Name 'Shell' -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
    [void][HomeTool.Shell]::SetCurrentProcessExplicitAppUserModelID($script:AppId)
} catch { Write-Verbose "No taskbar ID: $($_.Exception.Message)" }

$script:ProgramDir = Split-Path -Parent $PSCommandPath
$script:AssetsDir  = @((Join-Path $script:ProgramDir 'assets'), (Join-Path (Split-Path -Parent $script:ProgramDir) 'assets')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $script:AssetsDir) { $script:AssetsDir = Join-Path $script:ProgramDir 'assets' }
# The passenger list (data\titanic3.csv) sits beside the script in a release, or in Source\data while developing.
$script:DataFile = @((Join-Path $script:ProgramDir 'data\titanic3.csv'), (Join-Path (Split-Path -Parent $script:ProgramDir) 'data\titanic3.csv')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

function Get-DataDir {
    <# Public tools: %APPDATA%\<App Name>. Never inside Source\ (keeps personal data out of git) or a
       release folder (each version has its own). TPE_DATA_DIR overrides it (for tests). #>
    if ($env:TPE_DATA_DIR) { return $env:TPE_DATA_DIR }
    if (-not $script:IsPrivate) { return (Join-Path $env:APPDATA $script:AppName) }
    $up = Split-Path -Parent $script:ProgramDir
    if (@('Source', 'Builds') -contains (Split-Path -Leaf $up)) { return (Join-Path (Split-Path -Parent $up) 'Data') }
    return (Join-Path $script:ProgramDir 'Data')
}
$script:DataDir       = Get-DataDir
$script:SettingsPath  = Join-Path $script:DataDir 'settings.json'
$script:NotesPath     = Join-Path $script:DataDir 'notes.json'
$script:BackupsDir    = Join-Path $script:DataDir 'Backups'
$script:LogPath       = Join-Path $script:DataDir "$($script:AppName).log"
if (-not (Test-Path -LiteralPath $script:DataDir)) { New-Item -ItemType Directory -Path $script:DataDir -Force | Out-Null }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.IO.Compression, System.IO.Compression.FileSystem

# ---------------------------------------------------------------------------
#  Small helpers
# ---------------------------------------------------------------------------
function Write-AppLog {
    param([string]$Message)
    try { Add-Content -LiteralPath $script:LogPath -Value ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8 }
    catch { Write-Verbose "Couldn't write the log: $($_.Exception.Message)" }
}

function Get-AssetImage {
    <# A frozen image for a WPF Image or window Icon, or $null if the asset is missing. #>
    param([string]$Name)
    $path = Join-Path $script:AssetsDir $Name
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    if ($Name -like '*.ico') { return [Windows.Media.Imaging.BitmapFrame]::Create((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))), 'None', 'OnLoad') }   # every size of the .ico, so the taskbar and title bar get a sharp, full-size icon
    $img = New-Object Windows.Media.Imaging.BitmapImage
    $img.BeginInit()
    $img.StreamSource = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))
    $img.CacheOption = 'OnLoad'
    $img.EndInit(); $img.Freeze()
    return $img
}

function Get-AppSetting {
    <# Settings from settings.json in the data folder, with the defaults for anything unset. #>
    $s = [ordered]@{
        Look    = 'Light'    # Light, Dark or System
        Sort    = 'Name'     # Name, Class, Age, Fare
        View    = 'List'     # List or Stats
        Photos  = 'True'     # look up passengers' photos on Wikimedia Commons
        Window  = ''         # where the window was last: left,top,width,height,maximised
    }
    if (Test-Path -LiteralPath $script:SettingsPath) {
        try {
            $j = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { if ($s.Contains($p.Name)) { $s[$p.Name] = [string]$p.Value } }
        } catch { Write-AppLog "settings.json couldn't be read: $($_.Exception.Message)" }
    }
    return $s
}

function Save-AppSetting {
    try { ConvertTo-Json -InputObject ([pscustomobject]$script:Settings) -Depth 3 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8 }
    catch { Write-AppLog "settings.json couldn't be saved: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------------------
#  Look: Light, Dark or System (follow Windows), used from the next start.
#  The colour is fixed: it's chosen when the app is built, not in Settings.
#  The light and dark shades are worked out from it. (TPE_PREVIEW_ACCENT is only for making colour previews.)
# ---------------------------------------------------------------------------
$script:Settings = Get-AppSetting
function Test-DarkLook {
    switch ($script:Settings.Look) {
        'Dark' { return $true }
        'System' {
            try { return ([int](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme -eq 0) }
            catch { return $false }  # no theme setting in the registry: use the light look
        }
        default { return $false }
    }
}
$script:Dark = Test-DarkLook
$script:AccentColour = '#3D7EA6'   # Iceberg blue (chosen at build time; no colour setting in the app)
if ($env:TPE_PREVIEW_ACCENT -match '^#[0-9A-Fa-f]{6}$') { $script:AccentColour = $env:TPE_PREVIEW_ACCENT }
function Get-Mix([string]$A, [string]$B, [double]$Part) {
    <# Colour A mixed with colour B: Part 0 is all B, 1 is all A. #>
    $ca = [Windows.Media.ColorConverter]::ConvertFromString($A); $cb = [Windows.Media.ColorConverter]::ConvertFromString($B)
    $m = { param($x, $y) [byte][Math]::Round($x * $Part + $y * (1 - $Part)) }
    return '#{0:X2}{1:X2}{2:X2}' -f (& $m $ca.R $cb.R), (& $m $ca.G $cb.G), (& $m $ca.B $cb.B)
}
$tint = if ($script:Dark) {
    @{ Accent = (Get-Mix $script:AccentColour '#FFFFFF' 0.55); Select = (Get-Mix $script:AccentColour '#121418' 0.45); Hover = (Get-Mix $script:AccentColour '#121418' 0.22); Band = (Get-Mix $script:AccentColour '#121418' 0.16) }
} else {
    @{ Accent = $script:AccentColour; Select = (Get-Mix $script:AccentColour '#FFFFFF' 0.16); Hover = (Get-Mix $script:AccentColour '#FFFFFF' 0.07); Band = (Get-Mix $script:AccentColour '#FFFFFF' 0.12) }
}
$script:Palette = if ($script:Dark) {
    @{ Page = '#121418'; Card = '#1A1D23'; Line = '#2C313A'; ScrollThumb = '#2C313A'; Ink = '#E6E9EF'; Soft = '#9AA2B1'; AccentInk = '#FFFFFF'
       Field = '#101216'; Good = '#4CC38A'; Warn = '#E8A93E'; Bad = '#F07178'; Gold = '#F2B33D' }
} else {
    @{ Page = '#F4F5F8'; Card = '#FFFFFF'; Line = '#D9DCE4'; ScrollThumb = '#868C99'; Ink = '#1B1F27'; Soft = '#5A6170'; AccentInk = '#FFFFFF'
       Field = '#FFFFFF'; Good = '#1E8A57'; Warn = '#9A5B00'; Bad = '#B3261E'; Gold = '#B7791F' }
}
foreach ($k in $tint.Keys) { $script:Palette[$k] = $tint[$k] }
$script:Palette['Fill'] = $script:AccentColour   # buttons, ticks and bars: the full colour in both looks, so white text on it stays readable
$script:BrushConv = New-Object Windows.Media.BrushConverter
function Get-Brush([string]$Key) { return $script:BrushConv.ConvertFromString($script:Palette[$Key]) }

function Set-TitleBar([Windows.Window]$Window) {
    <# A dark title bar in the dark look (Windows 10 20H1 and later; older Windows ignores it). #>
    if (-not $script:Dark) { return }
    try {
        if (-not ('TpeDwm' -as [type])) { Add-Type -Namespace '' -Name 'TpeDwm' -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);' }
        $h = (New-Object Windows.Interop.WindowInteropHelper $Window).EnsureHandle()
        $on = 1; [void][TpeDwm]::DwmSetWindowAttribute($h, 20, [ref]$on, 4)
    } catch { Write-Verbose 'no dark title bar' }
}

function Expand-Xaml([string]$Xaml) {
    <# Puts the look's colours into a window's XAML ({Page}, {Ink} ...) and the shared styles in place of STYLES. #>
    $Xaml = $Xaml.Replace('STYLES', $script:Styles)
    foreach ($k in $script:Palette.Keys) { $Xaml = $Xaml.Replace("{$k}", $script:Palette[$k]) }
    return $Xaml
}

function New-XamlWindow {
    param([Parameter(Mandatory)][string]$Xaml, [Windows.Window]$Owner)
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Expand-Xaml $Xaml))))
    if ($Owner) { $w.Owner = $Owner; $w.Icon = $Owner.Icon }
    elseif ($script:AppIcon) { $w.Icon = $script:AppIcon }
    $w.Add_SourceInitialized({ Set-TitleBar $this })
    return $w
}
$script:AppIcon = Get-AssetImage 'Titanic-Passenger-Explorer.ico'

# The little x inside a type-in box empties it (any TextBox using the ClearBox style).
[Windows.EventManager]::RegisterClassHandler([Windows.Controls.TextBox], [Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($s, $e)
        if ($e.OriginalSource -is [Windows.Controls.Button] -and $e.OriginalSource.Name -eq 'ClearX') { $s.Clear(); [void]$s.Focus(); $e.Handled = $true }
    })

# Shared styles: rounded buttons (normal and accent), slim scroll bars, text boxes (ClearBox has
# its own clear button), tick boxes, round choice buttons, drop-down lists, list rows and menus.
$script:Styles = @'
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Background" Value="{Select}"/><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Accent" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="{Fill}"/><Setter Property="Foreground" Value="{AccentInk}"/><Setter Property="BorderBrush" Value="{Fill}"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderThickness="0" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.88"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Opacity" Value="0.7"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Small" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Padding" Value="9,4"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontSize" Value="13"/>
    </Style>
    <Style x:Key="BuThumb" TargetType="Thumb">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Thumb">
        <Border x:Name="T" CornerRadius="4" Background="{ScrollThumb}"/>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="{Soft}"/></Trigger>
          <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BuPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/><Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical">
          <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True" Width="6" HorizontalAlignment="Center" Margin="0,3">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Width" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Height" Value="12"/><Setter Property="MinHeight" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" Height="6" VerticalAlignment="Center" Margin="3,0">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Height" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{Field}"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="CaretBrush" Value="{Ink}"/><Setter Property="Padding" Value="8,0"/><Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
          <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="{AccentInk}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Box" Property="Background" Value="{Fill}"/><Setter TargetName="Box" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BigTick" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Focusable" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <Border x:Name="Box" Width="26" Height="26" CornerRadius="13" Background="Transparent" BorderBrush="{Line}" BorderThickness="2">
          <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="13" FontWeight="Bold" Foreground="{AccentInk}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Box" Property="Background" Value="{Fill}"/><Setter TargetName="Box" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="ComboToggle" TargetType="ToggleButton">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToggleButton">
        <Border x:Name="B" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6">
          <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{Soft}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Height" Value="32"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,4,0,0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox">
        <Grid>
          <ToggleButton Style="{StaticResource ComboToggle}" Focusable="False" ClickMode="Press"
                        IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"/>
          <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" Margin="10,0,32,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
          <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
            <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4" Margin="0,4,0,0"
                    MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
              <ScrollViewer MaxHeight="380" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,7" CornerRadius="4"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="Padding" Value="0"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="Foreground" Value="{Ink}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,7" CornerRadius="6" Margin="0,0,0,2"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ContextMenu">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu">
        <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4"><StackPanel IsItemsHost="True"/></Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
        <Border x:Name="B" Background="Transparent" Padding="12,7" CornerRadius="4"><ContentPresenter ContentSource="Header"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{Soft}"/><Setter Property="Margin" Value="0,10,0,4"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="8"/>
    </Style>
    <Style x:Key="ClearBox" TargetType="TextBox" BasedOn="{StaticResource {x:Type TextBox}}">
      <Setter Property="Height" Value="32"/><Setter Property="Padding" Value="8,0,30,0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
          <Grid>
            <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            <Button x:Name="ClearX" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{Soft}" HorizontalAlignment="Right" VerticalAlignment="Top"
                    Margin="0,4,4,0" Width="22" Height="22" Padding="0" Cursor="Hand" ToolTip="Clear" Focusable="False">
              <Button.Template><ControlTemplate TargetType="Button">
                <Border x:Name="C" Background="Transparent" CornerRadius="4"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
                <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="C" Property="Background" Value="{Hover}"/></Trigger></ControlTemplate.Triggers>
              </ControlTemplate></Button.Template>
            </Button>
          </Grid>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="Text" Value=""><Setter TargetName="ClearX" Property="Visibility" Value="Collapsed"/></Trigger>
          <Trigger Property="IsReadOnly" Value="True"><Setter TargetName="ClearX" Property="Visibility" Value="Collapsed"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/><Setter TargetName="ClearX" Property="Visibility" Value="Collapsed"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Ring" Width="18" Height="18" CornerRadius="9" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <Ellipse x:Name="Dot" Width="8" Height="8" Fill="{AccentInk}" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Ring" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Ring" Property="Background" Value="{Fill}"/><Setter TargetName="Ring" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Dot" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="{Accent}"/><Setter Property="Margin" Value="0,18,0,6"/>
    </Style>
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/><Setter Property="Foreground" Value="{Fill}"/><Setter Property="Background" Value="{Line}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ProgressBar">
        <Grid>
          <Border x:Name="PART_Track" CornerRadius="3" Background="{TemplateBinding Background}"/>
          <Border x:Name="PART_Indicator" CornerRadius="3" Background="{TemplateBinding Foreground}" HorizontalAlignment="Left"/>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
'@

#region MESSAGES
# ---------------------------------------------------------------------------
#  Messages and questions in the app's own look (not Windows' grey MessageBox)
# ---------------------------------------------------------------------------
$script:MessageXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="Height" Width="500" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,18,22,16">
    <TextBlock x:Name="MsgText" TextWrapping="Wrap" LineHeight="21"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
      <Button x:Name="MsgYes" Style="{StaticResource Accent}" MinWidth="84" IsDefault="True"/>
      <Button x:Name="MsgNo" MinWidth="84" Margin="0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

function Show-AppMessage {
    <# A message, or a question (with -NoText: $true for the first button). #>
    param([Parameter(Mandatory)][string]$Text, [string]$Title = $script:AppName, [string]$YesText = 'OK', [string]$NoText,
          [Windows.Window]$Owner = $script:Window)
    $w = New-XamlWindow $script:MessageXaml $Owner
    if (-not $Owner) { $w.WindowStartupLocation = 'CenterScreen' }
    $w.Title = $Title
    $w.FindName('MsgText').Text = $Text
    $yes = $w.FindName('MsgYes'); $no = $w.FindName('MsgNo')
    $yes.Content = $YesText
    if ($NoText) { $no.Content = $NoText } else { $no.Visibility = 'Collapsed'; $yes.Margin = '0'; $yes.IsCancel = $true }
    $script:MsgAnswer = $false
    $yes.Add_Click({ $script:MsgAnswer = $true; [Windows.Window]::GetWindow($this).Close() })
    $no.Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
    return $script:MsgAnswer
}
#endregion MESSAGES

$script:DataCredit = 'Passenger list: titanic3, data obtained from http://hbiostat.org/data courtesy of the Vanderbilt University Department of Biostatistics. It was put together by Thomas Cason from Encyclopedia Titanica as it stood in 1999 (see Simonoff, J. S. (1997), Journal of Statistics Education 5(1)). It lists the 1,309 passengers only, not the crew, and isn''t covered by this app''s MIT licence.'

#region ABOUT-BOX
# ---------------------------------------------------------------------------
#  About box (house style): logo, name, version, the one-line description,
#  the copyright and MIT licence, the repo link and where settings live.
# ---------------------------------------------------------------------------
$script:AboutXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22" MaxWidth="480">
    <StackPanel Orientation="Horizontal">
      <Image x:Name="AboutLogo" Width="64" Height="64" Margin="0,0,16,0" RenderOptions.BitmapScalingMode="HighQuality"/>
      <StackPanel VerticalAlignment="Center">
        <TextBlock x:Name="AboutName" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="AboutVersion" Foreground="{Soft}"/>
      </StackPanel>
    </StackPanel>
    <TextBlock x:Name="AboutDescription" TextWrapping="Wrap" Margin="0,14,0,0"/>
    <TextBlock x:Name="AboutList" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock x:Name="AboutData" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock Margin="0,10,0,0"><Hyperlink x:Name="AboutRepo" Foreground="{Accent}"><Run x:Name="AboutRepoText"/></Hyperlink></TextBlock>
    <TextBlock x:Name="AboutCopyright" Margin="0,4,0,0" Foreground="{Soft}"/>
    <Button x:Name="AboutClose" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,16,0,0" IsDefault="True" IsCancel="True"/>
  </StackPanel>
</Window>
'@

function Show-About {
    param([Windows.Window]$Owner)
    $w = New-XamlWindow $script:AboutXaml $Owner
    $w.Title = "About $script:AppName"
    $w.FindName('AboutLogo').Source       = Get-AssetImage 'Titanic-Passenger-Explorer.png'
    $w.FindName('AboutName').Text         = $script:AppName
    $w.FindName('AboutVersion').Text      = "Version $script:AppVersion"
    $w.FindName('AboutDescription').Text  = $script:Description
    $w.FindName('AboutList').Text         = $script:DataCredit
    $w.FindName('AboutData').Text         = "Your notes and settings: $script:DataDir"
    $w.FindName('AboutRepoText').Text     = $script:RepoUrl
    $w.FindName('AboutRepo').NavigateUri  = [Uri]$script:RepoUrl
    $w.FindName('AboutRepo').Add_RequestNavigate({ param($s, $e) Start-Process $e.Uri.AbsoluteUri; $e.Handled = $true })
    $w.FindName('AboutCopyright').Text    = "$script:Copyright  ·  MIT licence (the app, not the passenger list)"
    $w.FindName('AboutClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}
#endregion ABOUT-BOX

# ---------------------------------------------------------------------------
#  Help
# ---------------------------------------------------------------------------
$script:HelpText = @'
=== Getting started
## What it does
Titanic Passenger Explorer lists the 1,309 passengers who sailed on RMS Titanic in April 1912: who they were, which class they travelled in, where they boarded, what they paid, and whether they survived. Nothing is needed from the internet; the list comes with the app.
## The list
Each row has the passenger's class, name, who they were (woman, man, girl or boy, and their age), where they boarded and their home or where they were heading. On the right it says whether they survived (and in which lifeboat, if that's known) or were lost (and the body number, if their body was recovered).
Names are written the way the passenger list has them: surname first, then the title and first names. A married woman is listed under her husband's name, with her own name in brackets.
## A passenger's details
Pick someone to see everything the list says about them: what happened to them, their class, age, where and when they boarded, their ticket and fare (in pounds and in the old money of the time: pounds, shillings and pence), their cabin if it's known, the family they had aboard and who else was on the same ticket.
- Click a name under On the same ticket to go to that person.
- For the 110 well-known passengers with a page on English Wikipedia, Read about them on Wikipedia opens it in your web browser.

=== Finding people
## Find and surname
- Find looks for all the words you type in names, tickets, cabins, homes and destinations, lifeboats and your notes.
- Surname shows only the people with that surname (and married women whose maiden name it was).
- Each box has a Clear button.
## Narrow it down
On the left, Narrow it down has Women and men and Age, then Only show people: tick any of With a picture, Body recovered, Has a Wikipedia page and Cabin known. The number beside each tick is how many of the people picked so far it would show; tick more than one and only people who fit all of them are shown.
- Below that, the list narrows it to one class, one port (Southampton, Cherbourg or Queenstown) or one lifeboat.
- The tabs show everyone, the survivors, the people who were lost and My people (the ones you've starred or written notes about).
- Sort is beside Find my surname. Clear all puts everything back, ticks included.
## Stats
Stats (Ctrl+T) shows how many survived, drawn as bars: everyone, by class, women and men, by age, class and sex together, and by port. It counts the people picked on the left and with the find boxes and filters, so you can see, say, the survival of third-class passengers from Queenstown. Show list goes back.

=== My people
## Stars and notes
Click the star on a row (or press Space) to star someone, for example a relative or someone from your town. Star this passenger, above the notes in their details, does the same. Notes are saved as you type.
## Your own pictures
The passenger list has no photos, so you can add your own: pick someone and click Add a picture... (or the round outline next to their name), then choose a photo from your PC, such as one from a family album or one you're allowed to use. The top middle of it is shown in a circle, in the details and in the list. Clear picture takes it off. Your copy is kept in the app's own folder, so moving or deleting the original doesn't matter.
Starred people, people with notes and people with pictures are in the My people tab.
## Photos from Wikimedia Commons
About 1,066 passengers are linked to Wikidata, and about a hundred of them have a photo on Wikimedia Commons, mostly well-known first-class passengers.
- The first time the app runs, it fetches them quietly in the background, one a second, so they're in the list without clicking anyone (it takes about two minutes; the passenger you pick goes to the front).
- While they come, the bottom of the window says Loading pictures, with how many are done and a bar; it says All 99 pictures loaded when they're all here, then goes away.
- Each is fetched once and kept on this PC, and shown with its author and licence; click that line to open the photo's page.
- Only the passenger's Wikidata number and the photo's name are sent, nothing about you. A picture of your own always comes first.
- Settings can turn the online photos off; without the internet the app works just the same, only without them.
- If Wikimedia doesn't answer within 15 seconds, the app stops waiting for that photo and says so at the bottom of the window.

=== More
## Export and backups
- Export... saves the people shown, everyone, or just your people as a spreadsheet (CSV, opens in Excel).
- Backup... saves your stars, notes and pictures as one zip file, and Restore a backup puts one back (what you had is saved first in the Backups folder, just in case).
## Settings
Settings has the look (Light, Dark or the same as Windows, used from the next start) and the online photos on or off. Settings stays open after Save; Close shuts it.
## About the passenger list
The list is titanic3 from the Vanderbilt University Department of Biostatistics (data obtained from http://hbiostat.org/data courtesy of the Vanderbilt University Department of Biostatistics). Thomas Cason put it together from Encyclopedia Titanica as it stood in 1999. It covers passengers only, not the crew. Ages, lifeboats and other details are missing for some people, and researchers have corrected some details since 1999. An age shown as "about" was an estimate in the list. Fares are what the whole ticket cost, so people sharing a ticket show the same fare.
## Where your notes are kept
Your stars, notes and pictures are kept on this PC in %APPDATA%\Titanic Passenger Explorer: notes.json, settings.json, the Pictures folder (your pictures), the Photos folder (photos fetched from Wikimedia Commons) and the Backups folder. About shows the full path. Nothing is sent anywhere.
'@

function Show-Help {
    <# Help, one page per topic (buttons along the top). -Topic opens a page, such as More. #>
    param([string]$Topic = 'Getting started', $Owner = $script:Window)
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1100" Height="880" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14.5" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <DockPanel Margin="24,18,24,16">
    <WrapPanel x:Name="HelpTabs" DockPanel.Dock="Top" Margin="0,0,0,14"/>
    <Button x:Name="HelpClose" DockPanel.Dock="Bottom" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,14,0,0" IsCancel="True" IsDefault="True"/>
    <Border BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="0,10,0,0">
      <ScrollViewer x:Name="HelpScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="HelpHost" Margin="0,0,14,0" MaxWidth="880" HorizontalAlignment="Left"/></ScrollViewer>
    </Border>
  </DockPanel>
</Window>
'@
    $w = New-XamlWindow $x $Owner
    $w.Title = "$script:AppName Help"
    $pages = [ordered]@{}
    $name = ''
    foreach ($line in ($script:HelpText -split "`r?`n")) {
        if ($line -match '^=== (.+)$') { $name = $Matches[1]; $pages[$name] = New-Object System.Collections.Generic.List[string]; continue }
        if ($name) { $pages[$name].Add($line) }
    }
    $state = @{ Window = $w; Pages = $pages; Host = $w.FindName('HelpHost'); Scroll = $w.FindName('HelpScroll'); Tabs = $w.FindName('HelpTabs'); Buttons = @{} }
    $state.Show = {
        param($st, [string]$Page)
        $hostPanel = $st.Host
        $hostPanel.Children.Clear()
        foreach ($k in $st.Buttons.Keys) {
            $b = $st.Buttons[$k]
            if ($k -eq $Page) { $b.Style = $st.Window.FindResource('Accent') } else { $b.ClearValue([Windows.FrameworkElement]::StyleProperty) }
        }
        $title = New-Object Windows.Controls.TextBlock
        $title.Text = $Page; $title.FontSize = 22; $title.FontWeight = 'SemiBold'; $title.Margin = '0,0,0,4'
        [void]$hostPanel.Children.Add($title)
        foreach ($line in $st.Pages[$Page]) {
            if (-not $line.Trim()) { continue }
            $tb = New-Object Windows.Controls.TextBlock
            $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 22
            if ($line -match '^## (.+)$') {
                $tb.Text = $Matches[1]; $tb.FontWeight = 'SemiBold'; $tb.FontSize = 16; $tb.Foreground = Get-Brush 'Accent'; $tb.Margin = '0,16,0,6'
                [void]$hostPanel.Children.Add($tb); continue
            }
            $mark = ''
            if ($line -match '^(\d+)\. (.+)$') { $mark = "$($Matches[1])."; $line = $Matches[2] }
            elseif ($line -match '^- (.+)$') { $mark = [string][char]0x2022; $line = $Matches[1] }
            if ($mark) {
                $row = New-Object Windows.Controls.DockPanel
                $row.Margin = '6,2,0,4'
                $m = New-Object Windows.Controls.TextBlock
                $m.Text = $mark; $m.Width = 26; $m.Foreground = Get-Brush 'Accent'; $m.FontWeight = 'SemiBold'; $m.LineHeight = 22
                [Windows.Controls.DockPanel]::SetDock($m, 'Left')
                $tb.Text = $line
                [void]$row.Children.Add($m); [void]$row.Children.Add($tb)
                [void]$hostPanel.Children.Add($row); continue
            }
            $tb.Text = $line; $tb.Margin = '0,0,0,6'
            [void]$hostPanel.Children.Add($tb)
        }
        $st.Scroll.ScrollToTop()
    }
    foreach ($p in $pages.Keys) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $p; $b.Margin = '0,0,8,8'; $b.MinWidth = 90; $b.Tag = @{ St = $state; Page = $p }
        $b.Add_Click({ & $this.Tag.St.Show $this.Tag.St $this.Tag.Page })
        $state.Buttons[$p] = $b
        [void]$state.Tabs.Children.Add($b)
    }
    if (-not $pages.Contains($Topic)) { $Topic = @($pages.Keys)[0] }
    & $state.Show $state $Topic
    $w.FindName('HelpClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}

#region DATA
# ---------------------------------------------------------------------------
#  The passengers (data\titanic3.csv, comes with the app) and your notes
#  (notes.json in the data folder: a star and notes for anyone you like).
# ---------------------------------------------------------------------------
$script:UK  = [Globalization.CultureInfo]::GetCultureInfo('en-GB')
$script:Inv = [Globalization.CultureInfo]::InvariantCulture
$script:People = New-Object 'System.Collections.Generic.List[object]'
$script:ById   = @{}
$script:Marks  = @{}
$script:ClassNames = @{ 1 = 'First class'; 2 = 'Second class'; 3 = 'Third class' }
$script:ClassShort = @{ 1 = '1st'; 2 = '2nd'; 3 = '3rd' }
$script:Ports = [ordered]@{
    S = @{ Name = 'Southampton'; When = 'Wednesday 10 April 1912'; Where = 'England' }
    C = @{ Name = 'Cherbourg'; When = 'Wednesday 10 April 1912 (evening)'; Where = 'France' }
    Q = @{ Name = 'Queenstown'; When = 'Thursday 11 April 1912'; Where = 'Ireland (now Cobh)' }
}
$script:AgeBands = @('Children (under 13)', 'Teenagers (13 to 17)', '18 to 29', '30 to 44', '45 to 59', '60 and over', 'Age not known')

function Get-Number([string]$Text) {
    <# A number from the CSV, or $null if the cell is empty. #>
    $n = 0.0
    if ($Text -and [double]::TryParse($Text, [Globalization.NumberStyles]::Float, $script:Inv, [ref]$n)) { return $n }
    return $null
}

function Get-AgeBand($Age) {
    if ($null -eq $Age) { return 'Age not known' }
    if ($Age -lt 13) { return 'Children (under 13)' }
    if ($Age -lt 18) { return 'Teenagers (13 to 17)' }
    if ($Age -lt 30) { return '18 to 29' }
    if ($Age -lt 45) { return '30 to 44' }
    if ($Age -lt 60) { return '45 to 59' }
    return '60 and over'
}

function Get-AgeText($Age) {
    <# 0.92 -> 11 months; 28.5 (an estimate in the list) -> about 28; 29 -> 29. #>
    if ($null -eq $Age) { return '' }
    if ($Age -lt 1) { $m = [Math]::Max(1, [int][Math]::Round($Age * 12)); return $(if ($m -eq 1) { '1 month' } else { "$m months" }) }
    if ($Age - [Math]::Floor($Age) -ge 0.4) { return "about $([Math]::Floor($Age))" }
    return "$([int]$Age)"
}

function Format-OldMoney($Fare) {
    <# Pounds, shillings and pence: 20 shillings to the pound, 12 pence to the shilling. #>
    if ($null -eq $Fare) { return '' }
    $p = [int64][Math]::Round($Fare * 240)
    $l = [Math]::Floor($p / 240); $s = [Math]::Floor(($p % 240) / 12); $d = $p % 12
    return "£$l $($s)s $($d)d"
}

function Format-Fare($Fare) {
    if ($null -eq $Fare) { return 'not known' }
    if ($Fare -eq 0) { return '£0 (a free ticket)' }
    return "$(Format-OldMoney $Fare) (£$($Fare.ToString('0.00', $script:Inv)))"
}

function Get-BoatName([string]$Boat) {
    <# 13 -> lifeboat 13; C -> collapsible C. #>
    if ($Boat -match '^\d+$') { return "lifeboat $Boat" }
    return "collapsible $Boat"
}

function Get-BoatText([string[]]$Boats) {
    if (-not $Boats.Count) { return '' }
    if ($Boats.Count -eq 1) { return (Get-BoatName $Boats[0]) }
    return ((@($Boats | Select-Object -SkipLast 1 | ForEach-Object { Get-BoatName $_ }) -join ', ') + ' or ' + (Get-BoatName $Boats[-1]))
}

function Read-Passengers {
    <# The passenger list. Each person: Id (P0001...), Class, Survived, Name, Surname, Maiden, Sex, Age, Ticket, Fare, Cabin, Port, Boats, Body, Home... #>
    if (-not $script:DataFile) { throw 'The passenger list (data\titanic3.csv) is missing. Unzip the whole release folder and try again.' }
    $script:People.Clear(); $script:ById = @{}
    $n = 0
    foreach ($r in (Import-Csv -LiteralPath $script:DataFile -Encoding UTF8)) {
        $n++
        $name = "$($r.name)".Trim()
        $surname = if ($name.Contains(',')) { $name.Substring(0, $name.IndexOf(',')).Trim() } else { $name }
        $rest = if ($name.Contains(',')) { $name.Substring($name.IndexOf(',') + 1).Trim() } else { '' }
        $restShown = $rest -replace '^([A-Za-z ]+?)\.\s', '$1 '        # "Miss. Elisabeth" -> "Miss Elisabeth"
        $maiden = ''
        if ($rest -match '\(([^)"]+)\)') { $maiden = @($Matches[1].Trim() -split '\s+')[-1] }
        $age = Get-Number $r.age
        $fare = Get-Number $r.fare
        $sex = if ("$($r.sex)" -eq 'female') { 'female' } else { 'male' }
        $who = if ($null -ne $age -and $age -lt 18) { $(if ($sex -eq 'female') { 'Girl' } else { 'Boy' }) } else { $(if ($sex -eq 'female') { 'Woman' } else { 'Man' }) }
        $class = [int]$r.pclass
        $port = "$($r.embarked)".Trim()
        $boats = @("$($r.boat)" -split '\s+' | Where-Object { $_ })
        $p = [pscustomobject]@{
            Id = ('P{0:D4}' -f $n); Class = $class; Survived = ("$($r.survived)" -eq '1'); Name = $name
            Shown = $(if ($rest) { "$surname, $restShown" } else { $surname }); Surname = $surname; Maiden = $maiden
            Sex = $sex; Who = $who; Age = $age; AgeText = (Get-AgeText $age); AgeBand = (Get-AgeBand $age)
            SibSp = [int](Get-Number $r.sibsp); Parch = [int](Get-Number $r.parch)
            Ticket = "$($r.ticket)".Trim(); Fare = $fare; Cabin = "$($r.cabin)".Trim(); Port = $port
            PortName = $(if ($script:Ports.Contains($port)) { $script:Ports[$port].Name } else { '' })
            Boats = $boats; Body = "$($r.body)".Trim(); Home = "$($r.'home.dest')".Trim()
            FindText = ''; NameKey = ''; OnlyFlags = $null
        }
        $p.FindText = (@($p.Shown, $p.Ticket, $p.Cabin, $p.Home, $p.PortName, $script:ClassNames[$class], ($boats | ForEach-Object { Get-BoatName $_ }) -join ' ', $(if ($p.Body) { "body $($p.Body)" } else { '' })) -join ' ')
        $p.NameKey = ($surname -replace '^(de|van|del|von|di|du|le|la) ', '').ToLowerInvariant() + '|' + $restShown.ToLowerInvariant()
        $script:People.Add($p)
        $script:ById[$p.Id] = $p
    }
    # Passengers matched to Wikidata (data\wikidata.json: P0001 -> { Q, Photo, Wiki }), for the online photos:
    # Q is the Wikidata number, Photo says Commons has a photo, Wiki is the English Wikipedia page title.
    $script:WikiIds = @{}; $script:WikiPhoto = @{}; $script:WikiPage = @{}
    $wd = Join-Path (Split-Path -Parent $script:DataFile) 'wikidata.json'
    if (Test-Path -LiteralPath $wd) {
        try {
            foreach ($pr in (Get-Content -LiteralPath $wd -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties) {
                $v = $pr.Value
                if ($v -is [string]) { $script:WikiIds[$pr.Name] = $v; continue }
                if ("$($v.Q)" -match '^Q\d+$') { $script:WikiIds[$pr.Name] = "$($v.Q)" }
                if ($v.Photo) { $script:WikiPhoto[$pr.Name] = $true }
                if ($v.Wiki) { $script:WikiPage[$pr.Name] = "$($v.Wiki)" }
            }
        } catch { Write-AppLog "wikidata.json couldn't be read: $($_.Exception.Message)" }
    }
    # Who else was on the same ticket
    $script:ByTicket = @{}
    foreach ($p in $script:People) { if ($p.Ticket) { if (-not $script:ByTicket[$p.Ticket]) { $script:ByTicket[$p.Ticket] = New-Object System.Collections.ArrayList }; [void]$script:ByTicket[$p.Ticket].Add($p) } }
    Set-OnlyFlags
}

function Read-Notes {
    <# notes.json: { Marks: { P0001: { Name, Star, Notes } } }. The name is kept so a note still finds its person if the list is ever updated. #>
    $script:Marks = @{}
    if (-not (Test-Path -LiteralPath $script:NotesPath)) { return }
    try {
        $j = Get-Content -LiteralPath $script:NotesPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $j.Marks) { return }
        foreach ($pr in $j.Marks.PSObject.Properties) {
            $v = $pr.Value
            $id = $pr.Name
            if ($v.Name -and (-not $script:ById[$id] -or $script:ById[$id].Name -ne "$($v.Name)")) {
                $hit = @($script:People | Where-Object { $_.Name -eq "$($v.Name)" })[0]
                if ($hit) { $id = $hit.Id } else { Write-AppLog "A note for $($v.Name) didn't match anyone on the list; kept as it was." }
            }
            $script:Marks[$id] = [pscustomobject]@{ Star = [bool]$v.Star; Notes = "$($v.Notes)"; Name = "$($v.Name)"; Picture = $(if ("$($v.Picture)" -match '^[\w.-]+\.png$') { "$($v.Picture)" } else { '' }) }
        }
    } catch {
        Write-AppLog "notes.json couldn't be read: $($_.Exception.Message)"
        $bad = Join-Path $script:DataDir "notes (couldn't be read) $((Get-Date).ToString('yyyy-MM-dd HHmmss')).json"
        Copy-Item -LiteralPath $script:NotesPath -Destination $bad -Force
        [void](Show-AppMessage "Your notes couldn't be read, so the app has started without them. The file it couldn't read is kept as:`n$bad")
    }
}

function Save-Notes {
    $marks = [ordered]@{}
    foreach ($k in ($script:Marks.Keys | Sort-Object)) {
        $m = $script:Marks[$k]
        if (-not ($m.Star -or $m.Notes -or $m.Picture)) { continue }
        $nm = if ($script:ById[$k]) { $script:ById[$k].Name } else { $m.Name }
        $marks[$k] = [ordered]@{ Name = $nm; Star = $m.Star; Notes = $m.Notes; Picture = $m.Picture }
    }
    $doc = [ordered]@{ App = $script:AppName; Saved = (Get-Date).ToString('s'); Marks = $marks }
    $tmp = "$script:NotesPath.tmp"
    [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $doc -Depth 5), (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath $tmp -Destination $script:NotesPath -Force
}

function Get-Mark([string]$Id) {
    if (-not $script:Marks.ContainsKey($Id)) { $script:Marks[$Id] = [pscustomobject]@{ Star = $false; Notes = ''; Name = ''; Picture = '' } }
    return $script:Marks[$Id]
}
function Find-Mark([string]$Id) { if ($script:Marks.ContainsKey($Id)) { return $script:Marks[$Id] }; return $null }
function Test-Mine($Person) { $m = Find-Mark $Person.Id; return [bool]($m -and ($m.Star -or $m.Notes -or $m.Picture)) }

# Pictures: the list has no photos, so you can add your own (a family photo, or one you have the right to use).
# Each is a small square PNG in the Pictures folder of the data folder; no picture shows a plain outline.
$script:PicturesDir = Join-Path $script:DataDir 'Pictures'
$script:PictureCache = @{}
function Get-PicturePath([string]$Name) { if ($Name) { return (Join-Path $script:PicturesDir $Name) } else { return $null } }
function Get-PictureBrush([string]$Name) {
    <# The picture as a brush for a circle, or $null. #>
    $path = Get-PicturePath $Name
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    if ($script:PictureCache.ContainsKey($Name)) { return $script:PictureCache[$Name] }
    try {
        $ms = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.StreamSource = $ms; $bi.EndInit(); $bi.Freeze()
        $b = [Windows.Media.ImageBrush]::new($bi)   # ::new, not New-Object: a list binding can't use a wrapped brush
        $b.Stretch = 'UniformToFill'; $b.Freeze()
        $script:PictureCache[$Name] = $b
        return $b
    } catch { Write-AppLog "Picture $Name can't be read: $($_.Exception.Message)"; return $null }
}
function New-PictureFile([string]$Source, [string]$Id) {
    <# Turns any picture (JPG, PNG, BMP, GIF, TIFF) into a 300px square PNG in the Pictures folder: the top middle of it (where a face
       usually is), the right way up. Returns the new file's name. #>
    $ms = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($Source))
    $frame = [Windows.Media.Imaging.BitmapFrame]::Create($ms, [Windows.Media.Imaging.BitmapCreateOptions]::None, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
    [Windows.Media.Imaging.BitmapSource]$img = $frame
    $turn = 0
    try { switch ([int]$frame.Metadata.GetQuery('/app1/ifd/{ushort=274}')) { 3 { $turn = 180 } 6 { $turn = 90 } 8 { $turn = 270 } } } catch { $turn = 0 }   # no camera turn noted (PNG, BMP and so on)
    if ($turn) { $img = New-Object Windows.Media.Imaging.TransformedBitmap $img, (New-Object Windows.Media.RotateTransform $turn) }
    $side = [Math]::Min($img.PixelWidth, $img.PixelHeight)
    if ($side -lt 1) { throw 'The picture is empty.' }
    $top = if ($img.PixelHeight -gt $img.PixelWidth) { [int][Math]::Floor(($img.PixelHeight - $side) * 0.2) } else { 0 }   # portrait photos: keep the head
    $img = New-Object Windows.Media.Imaging.CroppedBitmap $img, (New-Object Windows.Int32Rect ([int][Math]::Floor(($img.PixelWidth - $side) / 2)), $top, $side, $side)
    if ($side -gt 300) { $k = 300.0 / $side; $img = New-Object Windows.Media.Imaging.TransformedBitmap $img, (New-Object Windows.Media.ScaleTransform $k, $k) }
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($img))
    if (-not (Test-Path -LiteralPath $script:PicturesDir)) { New-Item -ItemType Directory -Path $script:PicturesDir -Force | Out-Null }
    $name = '{0}-{1}.png' -f $Id, [guid]::NewGuid().ToString('N').Substring(0, 6)
    $fs = [IO.File]::Create((Get-PicturePath $name))
    try { $enc.Save($fs) } finally { $fs.Dispose() }
    return $name
}
# ---------------------------------------------------------------------------
#  Online photos: for passengers matched to Wikidata, the photo (if any) from
#  Wikimedia Commons, fetched when you pick them and kept in the Photos folder.
#  Only the passenger's Wikidata number and the photo's file name are sent.
# ---------------------------------------------------------------------------
$script:PhotosDir = Join-Path $script:DataDir 'Photos'
$script:PhotoJobs = @{}
function Get-ImageBrush([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
    if ($script:PictureCache.ContainsKey($Path)) { return $script:PictureCache[$Path] }
    try {
        $ms = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($Path))
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.StreamSource = $ms; $bi.EndInit(); $bi.Freeze()
        $b = [Windows.Media.ImageBrush]::new($bi)
        $b.Stretch = 'UniformToFill'; $b.AlignmentY = 'Top'; $b.Freeze()
        $script:PictureCache[$Path] = $b
        return $b
    } catch { Write-AppLog "Photo $Path can't be read: $($_.Exception.Message)"; return $null }
}

function Get-OnlinePhoto($Person) {
    <# The cached Commons photo for a passenger: an object with Path, Artist, Licence and Page; or $null (none, not looked up, or turned off). #>
    if ($script:Settings.Photos -eq 'False') { return $null }
    $q = $script:WikiIds[$Person.Id]
    if (-not $q) { return $null }
    $j = Join-Path $script:PhotosDir "$q.json"
    if (-not (Test-Path -LiteralPath $j)) { return $null }
    try { $o = Get-Content -LiteralPath $j -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }  # a damaged cache file counts as no photo
    if (-not $o.Image) { return $null }
    $path = Join-Path $script:PhotosDir ([IO.Path]::GetFileName([string]$o.Image))
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return [pscustomobject]@{ Path = $path; Artist = [string]$o.Artist; Licence = [string]$o.Licence; Page = [string]$o.Page }
}

function Test-PhotoChecked([string]$Q) {
    <# Looked up already? A "no photo" answer is asked again after 30 days, in case one has been added. #>
    $j = Join-Path $script:PhotosDir "$Q.json"
    if (-not (Test-Path -LiteralPath $j)) { return $false }
    try { $o = Get-Content -LiteralPath $j -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $false }  # a damaged cache file is looked up again
    if ($o.Image) { return $true }
    $when = [datetime]::MinValue
    [void][datetime]::TryParse([string]$o.Checked, $script:Inv, [Globalization.DateTimeStyles]::None, [ref]$when)
    return ((Get-Date) - $when).TotalDays -lt 30
}

$script:PhotoWork = {
    <# Runs in the background: asks Wikidata for the passenger's picture (P18) and Commons for a copy 330px wide
       (one of Wikimedia's standard thumbnail sizes, which it asks apps to use) and its credit.
       Returns 'Done', 'Busy:<seconds>' when Wikimedia says to slow down, or throws for anything else. #>
    param([string]$Q, [string]$Dir, [string]$Mock, [string]$Agent)
    $out = Join-Path $Dir "$Q.json"
    $save = { param($o) [IO.File]::WriteAllText($out, ($o | ConvertTo-Json), (New-Object Text.UTF8Encoding $false)) }
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
    if ($Mock) {   # tests: the answers come from a folder instead of the internet
        Start-Sleep -Milliseconds 100
        $busy = Join-Path $Mock "$Q.busy"
        if ((Test-Path -LiteralPath $busy) -and -not (Test-Path -LiteralPath "$out.wasbusy")) { Set-Content "$out.wasbusy" 'x'; return 'Busy:1' }
        if (Test-Path -LiteralPath (Join-Path $Mock "$Q.json")) { Copy-Item (Join-Path $Mock "$Q.json"), (Join-Path $Mock "$Q.jpg") $Dir -Force -ErrorAction SilentlyContinue }
        else { & $save ([ordered]@{ Q = $Q; Image = ''; Checked = (Get-Date).ToString('s') }) }
        return 'Done'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $get = {
        # Wikimedia gets 15 seconds to answer, and 15 seconds between pieces of the reply, so a server
        # that never answers can't hold up the queue. Throws 'TIMEOUT:<host>' when it doesn't.
        param([string]$Url, [string]$File)
        $req = [Net.HttpWebRequest]::Create($Url)
        $req.UserAgent = $Agent
        $req.Timeout = 15000; $req.ReadWriteTimeout = 15000
        try {
            $resp = $req.GetResponse()
            try {
                $in = $resp.GetResponseStream()
                if ($File) { $fs = [IO.File]::Create($File); try { $in.CopyTo($fs) } finally { $fs.Dispose() }; return '' }
                return (New-Object IO.StreamReader($in, [Text.Encoding]::UTF8)).ReadToEnd()
            } finally { $resp.Close() }
        } catch {
            if ($File -and (Test-Path -LiteralPath $File)) { Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue }
            $ex = $_.Exception
            while ($ex -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
            if ($ex -and $ex.Status -eq [Net.WebExceptionStatus]::Timeout) { throw "TIMEOUT:$(([Uri]$Url).Host)" }
            $r = if ($ex) { $ex.Response } else { $null }
            if ($r -and [int]$r.StatusCode -eq 429) { $ra = 0; [void][int]::TryParse("$($r.Headers['Retry-After'])", [ref]$ra); throw "BUSY:$ra" }
            throw
        }
    }
    try {
        $j = (& $get "https://www.wikidata.org/w/api.php?action=wbgetclaims&format=json&property=P18&entity=$Q") | ConvertFrom-Json
        $file = @($j.claims.P18 | ForEach-Object { $_.mainsnak.datavalue.value } | Where-Object { $_ })[0]
        if (-not $file) { & $save ([ordered]@{ Q = $Q; Image = ''; Checked = (Get-Date).ToString('s') }); return 'Done' }
        $c = (& $get ('https://commons.wikimedia.org/w/api.php?action=query&format=json&prop=imageinfo&iiprop=url|extmetadata&iiurlwidth=330&titles=' + [Uri]::EscapeDataString("File:$file"))) | ConvertFrom-Json
        $ii = @(@($c.query.pages.PSObject.Properties)[0].Value.imageinfo)[0]
        if (-not $ii -or -not $ii.thumburl) { & $save ([ordered]@{ Q = $Q; Image = ''; Checked = (Get-Date).ToString('s') }); return 'Done' }
        $clean = { param($h) $h = "$h" -replace '(?is)<span[^>]*display:\s*none[^>]*>.*?</span>', '' -replace '<[^>]+>', ' '; ([Net.WebUtility]::HtmlDecode($h) -replace '\s+', ' ').Trim() }
        $ext = if ($ii.thumburl -match '\.png(\?|$)') { 'png' } elseif ($ii.thumburl -match '\.webp(\?|$)') { 'webp' } else { 'jpg' }
        & $get ([string]$ii.thumburl) (Join-Path $Dir "$Q.$ext") | Out-Null
        & $save ([ordered]@{ Q = $Q; Image = "$Q.$ext"; File = [string]$file; Artist = (& $clean $ii.extmetadata.Artist.value); Licence = (& $clean $ii.extmetadata.LicenseShortName.value)
                             Page = [string]$ii.descriptionurl; Checked = (Get-Date).ToString('s') })
        return 'Done'
    } catch {
        if ("$($_.Exception.Message)" -match '^BUSY:(\d+)') { return "Busy:$($Matches[1])" }
        if ("$($_.Exception.Message)" -match '^TIMEOUT:(.*)') { return "Timeout:$($Matches[1])" }
        throw
    }
}

# Photos are fetched one at a time from a queue, a second apart, so Wikimedia isn't asked too much at once.
# The passenger you pick goes to the front; everyone else with a photo is fetched in the background once.
$script:PhotoQueue = New-Object System.Collections.Generic.List[string]   # passenger ids
$script:PhotoNextAt = [datetime]::MinValue
$script:PhotoWait = 0          # seconds to wait after Wikimedia says it's busy (doubles each time)
$script:PhotoTries = @{}       # Q -> failed tries this session (gives up after 3 until the app is started again)
$script:PhotoBad = @{}         # Q -> $true when Commons had no usable photo (so With a picture doesn't count them)
$script:PhotoTimeoutSaid = $false   # the "didn't answer within 15 seconds" line has been shown (once until a photo arrives)
$script:PhotoAgent = 'TitanicPassengerExplorer/1.00 (https://github.com/jason4bury/Titanic-Passenger-Explorer; Windows desktop app)'

function Test-PhotosOn { return ($script:Settings.Photos -ne 'False') }

function Read-PhotoBad {
    <# Passengers whose photo is known not to be usable (from the cache), so the With a picture count is honest. #>
    $script:PhotoBad = @{}
    if (-not (Test-Path -LiteralPath $script:PhotosDir)) { return }
    foreach ($f in Get-ChildItem -LiteralPath $script:PhotosDir -Filter 'Q*.json' -ErrorAction SilentlyContinue) {
        try { $o = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json; if (-not $o.Image) { $script:PhotoBad[$f.BaseName] = $true } } catch { Write-AppLog "Couldn't read the photo note $($f.Name): $($_.Exception.Message)" }
    }
}

function Test-HasPhoto([string]$Id) {
    <# A Commons photo is expected (or already here) for this passenger. #>
    $q = $script:WikiIds[$Id]
    return [bool]($q -and $script:WikiPhoto.ContainsKey($Id) -and -not $script:PhotoBad.ContainsKey($q))
}

function Start-PhotoLookup($Person, [switch]$Background) {
    <# Puts a passenger's photo in the queue (at the front, unless -Background). Returns $true if it was queued. #>
    if (-not (Test-PhotosOn)) { return $false }
    $q = $script:WikiIds[$Person.Id]
    if (-not $q -or (Test-PhotoChecked $q) -or [int]$script:PhotoTries[$q] -ge 3) { return $false }
    if ($script:PhotoJobs.ContainsKey($q)) { return $true }
    [void]$script:PhotoQueue.Remove($Person.Id)
    if ($Background) { $script:PhotoQueue.Add($Person.Id) } else { $script:PhotoQueue.Insert(0, $Person.Id) }
    if (-not $script:PhotoTimer.IsEnabled) { $script:PhotoTimer.Start() }
    if (-not $Background -and -not $script:PhotoJobs.Count) { Complete-PhotoLookup }   # start it now if nothing else is being fetched
    return $true
}

function Start-PhotoPrefetch {
    <# Queues every passenger with a Commons photo that isn't here yet, so the list shows them without clicking. #>
    if (-not (Test-PhotosOn) -or $env:TPE_NO_PREFETCH) { return 0 }
    $n = 0
    foreach ($p in $script:People) { if ((Test-HasPhoto $p.Id) -and (Start-PhotoLookup $p -Background)) { $n++ } }
    $script:PhotoTotal = $n
    Update-PhotoProgress
    return $n
}

$script:PhotoTotal = 0          # how many the background fetch started with (0 = no line shown)
function Update-PhotoProgress {
    <# The "Loading pictures... 23 of 99" line at the bottom while the photos are fetched in the background. #>
    $ui = $script:UI
    if (-not $ui -or -not $ui.PhotoProgress) { return }
    if ($script:PhotoTotal -le 0 -or -not (Test-PhotosOn)) { $ui.PhotoProgress.Visibility = 'Collapsed'; return }
    $left = @($script:PhotoQueue | Where-Object { $script:WikiPhoto.ContainsKey($_) }).Count + $script:PhotoJobs.Count
    $done = [Math]::Max(0, [Math]::Min($script:PhotoTotal, $script:PhotoTotal - $left))
    $ui.PhotoProgress.Visibility = 'Visible'
    $ui.PhotoBarBox.Visibility = 'Visible'
    if (-not $left) {
        $got = @($script:People | Where-Object { $script:WikiPhoto.ContainsKey($_.Id) -and (Get-OnlinePhoto $_) }).Count
        $ui.TxtPhotoLoad.Text = if ($got -ge $script:PhotoTotal) { $(if ($got -eq 1) { 'Picture loaded' } else { "All $got pictures loaded" }) }
                                else { "$got pictures loaded (the rest couldn't be fetched; they're tried again next time)" }
        $ui.PhotoBar.Width = $ui.PhotoBarBox.Width
        $script:PhotoTotal = 0
        # Say so for a few seconds, then hide the line
        $t = New-Object Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromSeconds($(if ($env:TPE_TEST_HOOK) { 1 } else { 5 }))
        $t.Add_Tick({ param($s) $s.Stop(); if ($script:PhotoTotal -le 0) { $script:UI.PhotoProgress.Visibility = 'Collapsed' } })
        $t.Start()
        return
    }
    if ($script:PhotoWait -gt 0 -and (Get-Date) -lt $script:PhotoNextAt -and -not $script:PhotoJobs.Count) {
        $ui.TxtPhotoLoad.Text = "Waiting for Wikimedia, trying again shortly...  ($done of $($script:PhotoTotal))"
    } else {
        $ui.TxtPhotoLoad.Text = "Loading pictures...  $done of $($script:PhotoTotal)"
    }
    $ui.PhotoBar.Width = $ui.PhotoBarBox.Width * $done / $script:PhotoTotal
}

function Test-PhotoQueued([string]$Id) {
    $q = $script:WikiIds[$Id]
    return [bool]($q -and ($script:PhotoJobs.ContainsKey($q) -or $script:PhotoQueue.Contains($Id)))
}

function Complete-PhotoLookup {
    <# The timer: shows each photo that has arrived, then starts the next one in the queue. #>
    foreach ($q in @($script:PhotoJobs.Keys)) {
        $job = $script:PhotoJobs[$q]
        if (-not $job.Handle.IsCompleted) { continue }
        $result = ''
        try {
            $result = "$(@($job.PS.EndInvoke($job.Handle))[-1])"
            # HadErrors is also set by an error the look-up caught itself (a time-out, or Wikimedia saying it's busy), so those answers stand
            if ($job.PS.HadErrors -and $result -notmatch '^(Done|Busy:\d+|Timeout:.*)$') { $result = 'Error'; Write-AppLog "Photo lookup for $q`: $($job.PS.Streams.Error[0])" }
        } catch { $result = 'Error'; Write-AppLog "Photo lookup for $q failed (no internet?): $($_.Exception.Message)" }
        $job.PS.Dispose()
        $script:PhotoJobs.Remove($q)
        $p = $script:ById[$job.Id]
        if ($result -match '^Busy:(\d+)') {
            # Wikimedia asked us to slow down: wait (as long as it says, or longer each time), then try again
            $script:PhotoWait = [Math]::Min(300, [Math]::Max([int]$Matches[1], [Math]::Max(10, $script:PhotoWait * 2)))
            if ($env:TPE_PHOTO_MOCK) { $script:PhotoWait = 1 }
            $script:PhotoNextAt = (Get-Date).AddSeconds($script:PhotoWait)
            Write-AppLog "Wikimedia is busy; waiting $($script:PhotoWait)s before the next photo."
            if ($p -and -not $script:PhotoQueue.Contains($p.Id)) { $script:PhotoQueue.Insert(0, $p.Id) }
            continue
        }
        $script:PhotoWait = 0
        if ($result -match '^Timeout:(.*)') {
            # Wikimedia didn't answer within 15 seconds: say so once (not for every photo), and carry on with the rest
            Write-AppLog "Photo lookup for $q`: $($Matches[1]) didn't answer within 15 seconds."
            if (-not $script:PhotoTimeoutSaid) { $script:PhotoTimeoutSaid = $true; Set-Status "Wikimedia didn't answer within 15 seconds, so a photo wasn't fetched. Check your connection, then pick the passenger again to try again." 'Warn' }
        } elseif ($result -eq 'Done') { $script:PhotoTimeoutSaid = $false }
        if ($result -ne 'Done') { $script:PhotoTries[$q] = 1 + [int]$script:PhotoTries[$q] }
        elseif ($p -and $script:WikiPhoto.ContainsKey($p.Id)) {
            # Make sure the photo can be shown; if it can't (or there's none now), don't promise one
            $op = Get-OnlinePhoto $p
            if (-not $op -or -not (Get-ImageBrush $op.Path)) {
                $script:PhotoBad[$q] = $true
                $j = Join-Path $script:PhotosDir "$q.json"
                if ($op) { [IO.File]::WriteAllText($j, ([ordered]@{ Q = $q; Image = ''; Checked = (Get-Date).ToString('s'); Note = "The photo couldn't be shown" } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false)) }
            }
        }
        if ($p) { Update-Row $p; if ((Get-SelectedPerson) -and (Get-SelectedPerson).Id -eq $p.Id) { Show-DetailPicture $p } }
    }
    if (-not $script:PhotoJobs.Count -and $script:PhotoQueue.Count -and (Get-Date) -ge $script:PhotoNextAt) {
        while ($script:PhotoQueue.Count) {
            $id = $script:PhotoQueue[0]; $script:PhotoQueue.RemoveAt(0)
            $q = $script:WikiIds[$id]
            if (-not $q -or (Test-PhotoChecked $q) -or -not (Test-PhotosOn)) { continue }
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript($script:PhotoWork.ToString()).AddArgument($q).AddArgument($script:PhotosDir).AddArgument([string]$env:TPE_PHOTO_MOCK).AddArgument($script:PhotoAgent)
            $script:PhotoJobs[$q] = @{ PS = $ps; Handle = $ps.BeginInvoke(); Id = $id }
            $script:PhotoNextAt = (Get-Date).AddMilliseconds($(if ($env:TPE_PHOTO_MOCK) { 50 } else { 1000 }))
            $sel = Get-SelectedPerson
            if ($sel -and $sel.Id -eq $id) { Show-DetailPicture $sel }
            break
        }
    }
    if (-not $script:PhotoJobs.Count -and -not $script:PhotoQueue.Count) { $script:PhotoTimer.Stop() }
    Update-PhotoProgress
}

function Remove-PictureFile([string]$Name) {
    $path = Get-PicturePath $Name
    if ($path -and (Test-Path -LiteralPath $path)) { try { Remove-Item -LiteralPath $path -Force } catch { Write-AppLog "Couldn't remove picture $($Name): $($_.Exception.Message)" } }
    if ($Name) { $script:PictureCache.Remove($Name) }
}

function Test-Words([string]$Haystack, [string[]]$Words) {
    foreach ($w in $Words) { if ($Haystack.IndexOf($w, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false } }
    return $true
}
#endregion DATA

#region FORMS
$script:SettingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="540" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,8,22,16">
    <TextBlock Text="Look" Style="{StaticResource Section}"/>
    <StackPanel Orientation="Horizontal">
      <RadioButton x:Name="StLight" Content="Light" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StDark" Content="Dark" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StSystem" Content="The same as Windows" GroupName="Look" Margin="0,4,0,0"/>
    </StackPanel>
    <TextBlock Text="The look is used the next time the app starts." Foreground="{Soft}" FontSize="12" Margin="0,10,0,0"/>
    <TextBlock Text="Photos" Style="{StaticResource Section}"/>
    <CheckBox x:Name="StPhotos" Content="Look up passengers' photos online (Wikimedia Commons)" Margin="0,4,0,0"/>
    <TextBlock Text="The photos of passengers who have one on Wikimedia Commons (about a hundred) are fetched once, in the background, and kept on this PC. Only the passenger's Wikidata number is sent, nothing about you. Turn it off to use the app without the internet." Foreground="{Soft}" FontSize="12" TextWrapping="Wrap" Margin="28,6,0,0"/>
    <DockPanel Margin="0,18,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="BtnSave" Content="Save" Style="{StaticResource Accent}" MinWidth="90" IsDefault="True"/>
        <Button x:Name="BtnClose" Content="Close" MinWidth="90" Margin="0" IsCancel="True"/>
      </StackPanel>
      <TextBlock x:Name="StMessage" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

function Show-Settings {
    <# Settings: stays open after Save (house rule); Close shuts it. #>
    $w = New-XamlWindow $script:SettingsXaml $script:Window
    $w.Title = 'Settings'
    $f = @{}
    foreach ($n in 'StLight', 'StDark', 'StSystem', 'StPhotos', 'StMessage', 'BtnSave', 'BtnClose') { $f[$n] = $w.FindName($n) }
    $f.StPhotos.IsChecked = ($script:Settings.Photos -ne 'False')
    switch ($script:Settings.Look) { 'Dark' { $f.StDark.IsChecked = $true } 'System' { $f.StSystem.IsChecked = $true } default { $f.StLight.IsChecked = $true } }
    $clear = { $f.StMessage.Text = '' }
    foreach ($b in $f.StLight, $f.StDark, $f.StSystem, $f.StPhotos) { $b.Add_Click($clear) }
    $f.BtnClose.Add_Click({ $w.Close() })
    $f.BtnSave.Add_Click({
            $script:Settings.Look = if ($f.StDark.IsChecked) { 'Dark' } elseif ($f.StSystem.IsChecked) { 'System' } else { 'Light' }
            $script:Settings.Photos = if ($f.StPhotos.IsChecked) { 'True' } else { 'False' }
            Save-AppSetting
            $script:RowCache = @{}
            if (Test-PhotosOn) { [void](Start-PhotoPrefetch) } else { $script:PhotoQueue.Clear(); $script:PhotoTotal = 0; Update-PhotoProgress }
            Show-People -Keep
            $f.StMessage.Foreground = Get-Brush 'Good'
            $f.StMessage.Text = if ($script:Settings.Look -ne $script:StartLook) { 'Saved. The new look is used the next time the app starts.' } else { 'Saved.' }
        })
    [void]$w.ShowDialog()
}
#endregion FORMS

#region EXPORT
# ---------------------------------------------------------------------------
#  Spreadsheets and backups
# ---------------------------------------------------------------------------
function Get-ExcelText([string]$Value) {
    <# Excel turns 1-2 into a date and 007 into 7: values like those are written as ="..." so they stay as typed. #>
    $v = "$Value"
    if ($v -match '^\s*[-+]?[\d\s./:,-]+\s*$' -and $v -notmatch '^[1-9]\d{0,14}$' -and $v -notmatch '^\d+\.\d+$') { return '="' + $v.Replace('"', '""') + '"' }
    if ($v -match '^[=+\-@]') { return '="' + $v.Replace('"', '""') + '"' }
    return $v
}

function Write-Csv([string]$Path, [string[]]$Head, [object[]]$Rows) {
    $q = { param($s) '"' + "$s".Replace('"', '""') + '"' }
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine((($Head | ForEach-Object { & $q $_ }) -join ','))
    foreach ($r in $Rows) {
        $cells = foreach ($k in $r.Keys) { & $q (Get-ExcelText (("$($r[$k])") -replace "`r?`n", ' ')) }
        [void]$sb.AppendLine(($cells -join ','))
    }
    [IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object Text.UTF8Encoding $true))
}

function Get-SavePath([string]$Title, [string]$Filter, [string]$Name, [string]$Path) {
    if ($Path) { return $Path }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = $Title; $dlg.Filter = $Filter; $dlg.FileName = $Name
    if ($dlg.ShowDialog($script:Window)) { return $dlg.FileName }
    return $null
}

function Export-PeopleCsv {
    param([string]$Path, [ValidateSet('Shown', 'All', 'Mine')][string]$Which = 'Shown')
    $name = switch ($Which) { 'All' { 'Titanic passengers' } 'Mine' { 'Titanic - my people' } default { 'Titanic passengers (picked)' } }
    $file = Get-SavePath 'Save the passengers as a spreadsheet' 'CSV spreadsheet (opens in Excel)|*.csv' "$name $((Get-Date).ToString('yyyy-MM-dd')).csv" $Path
    if (-not $file) { return }
    $set = switch ($Which) {
        'All'  { @($script:People | Sort-Object NameKey) }
        'Mine' { @($script:People | Where-Object { Test-Mine $_ } | Sort-Object NameKey) }
        default { @($script:Rows | ForEach-Object { $_.Person }) }
    }
    $rows = foreach ($p in $set) {
        $m = Find-Mark $p.Id
        [ordered]@{ Name = $p.Shown; Class = $script:ClassNames[$p.Class]; Sex = $(if ($p.Sex -eq 'female') { 'Female' } else { 'Male' }); Age = $p.AgeText
            Fate = $(if ($p.Survived) { 'Survived' } else { 'Lost' }); Boat = ($p.Boats -join ' or '); Body = $p.Body; Port = $p.PortName
            Ticket = $p.Ticket; Fare = $(if ($null -ne $p.Fare) { $p.Fare.ToString('0.00', $script:Inv) } else { '' }); Old = (Format-OldMoney $p.Fare)
            Cabin = $p.Cabin; Home = $p.Home; SibSp = "$($p.SibSp)"; Parch = "$($p.Parch)"
            Star = $(if ($m -and $m.Star) { 'Yes' } else { '' }); Notes = $(if ($m) { $m.Notes } else { '' }) }
    }
    Write-Csv $file @('Name', 'Class', 'Sex', 'Age', 'Survived or lost', 'Lifeboat', 'Body number', 'Boarded at', 'Ticket', 'Fare (£)', 'Fare (old money)', 'Cabin',
                      'Home or destination', 'Brothers, sisters, husband or wife aboard', 'Parents or children aboard', 'Starred', 'My notes') @($rows)
    Set-Status "Saved $(@($rows).Count) passengers to $file." 'Good'
}

function New-BackupZip([string]$Path) {
    Save-Notes
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $script:NotesPath, 'notes.json')
        foreach ($m in $script:Marks.Values) {
            $pic = Get-PicturePath $m.Picture
            if ($pic -and (Test-Path -LiteralPath $pic)) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $pic, "Pictures/$($m.Picture)") }
        }
        if (Test-Path -LiteralPath $script:SettingsPath) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $script:SettingsPath, 'settings.json') }
    } finally { $zip.Dispose() }
}

function Save-Backup {
    param([string]$Path)
    $file = Get-SavePath 'Save a backup' 'Backup (zip)|*.zip' "$script:AppName backup $((Get-Date).ToString('yyyy-MM-dd')).zip" $Path
    if (-not $file) { return }
    New-BackupZip $file
    Set-Status "Backup saved: $file." 'Good'
}

function Restore-Backup {
    param([string]$Path, [switch]$Yes)   # given: skip the open box (and, with -Yes, the question)
    $file = $Path
    if (-not $file) {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Restore a backup'; $dlg.Filter = 'Backup (zip)|*.zip'
        if (-not $dlg.ShowDialog($script:Window)) { return }
        $file = $dlg.FileName
    }
    $zip = $null
    try {
        $zip = [IO.Compression.ZipFile]::OpenRead($file)
        $entry = $zip.GetEntry('notes.json')
        if (-not $entry) { [void](Show-AppMessage "That zip isn't a $script:AppName backup (it has no notes.json)." 'Restore'); return }
        $sr = New-Object IO.StreamReader $entry.Open(); $json = $sr.ReadToEnd(); $sr.Close()
        try { $j = $json | ConvertFrom-Json } catch { [void](Show-AppMessage "That backup's notes couldn't be read." 'Restore'); return }
        $count = @($j.Marks.PSObject.Properties).Count
        if (-not $Yes -and -not (Show-AppMessage "Put back the stars, notes and pictures in this backup ($count people)? What you have now is replaced, but it's saved first in the Backups folder, just in case." 'Restore' 'Restore' 'Cancel')) { return }
        if (-not (Test-Path -LiteralPath $script:BackupsDir)) { New-Item -ItemType Directory -Path $script:BackupsDir -Force | Out-Null }
        $before = Join-Path $script:BackupsDir "Before restore $((Get-Date).ToString('yyyy-MM-dd HHmmss')).zip"
        New-BackupZip $before
        [IO.File]::WriteAllText($script:NotesPath, $json, (New-Object Text.UTF8Encoding $false))
        foreach ($en in @($zip.Entries | Where-Object { $_.FullName -match '^Pictures/[\w.-]+\.png$' })) {
            if (-not (Test-Path -LiteralPath $script:PicturesDir)) { New-Item -ItemType Directory -Path $script:PicturesDir -Force | Out-Null }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($en, (Get-PicturePath $en.Name), $true)
            $script:PictureCache.Remove($en.Name)
        }
    } finally { if ($zip) { $zip.Dispose() } }
    Read-Notes
    $script:RowCache = @{}
    Show-People
    Set-Status "Restored your stars, notes and pictures. What you had before is in $before." 'Good'
}
#endregion EXPORT

#region SCREEN
# ---------------------------------------------------------------------------
#  Main window
# ---------------------------------------------------------------------------
$mainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1300" Height="820" MinWidth="1080" MinHeight="600" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="14" Background="{Page}" Foreground="{Ink}">
  <Window.Resources>
STYLES
    <Style x:Key="StarTick" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Focusable" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <Border Background="Transparent" Width="28" Height="28">
          <TextBlock x:Name="S" Text="&#xE734;" FontFamily="Segoe MDL2 Assets" FontSize="15" Foreground="{Soft}" Opacity="0.55" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="S" Property="Foreground" Value="{Soft}"/></Trigger>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="S" Property="Text" Value="&#xE735;"/><Setter TargetName="S" Property="Foreground" Value="{Gold}"/><Setter TargetName="S" Property="Opacity" Value="1"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <DataTemplate x:Key="RowTemplate">
      <DockPanel>
        <Border DockPanel.Dock="Left" Width="38" Height="38" CornerRadius="19" Background="{Band}" Margin="0,0,12,0" VerticalAlignment="Center" ToolTip="{Binding ClassName}">
          <Grid>
            <TextBlock Text="{Binding ClassNo}" FontWeight="SemiBold" FontSize="12.5" Foreground="{Accent}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <Ellipse Fill="{Binding Picture}"/>
          </Grid>
        </Border>
        <CheckBox x:Name="StarTick" DockPanel.Dock="Right" Style="{StaticResource StarTick}" IsChecked="{Binding Star, Mode=OneWay}" VerticalAlignment="Center" Margin="8,0,0,0" ToolTip="Star this passenger (Space)"/>
        <TextBlock DockPanel.Dock="Right" Text="&#xE70B;" FontFamily="Segoe MDL2 Assets" Foreground="{Soft}" FontSize="13" VerticalAlignment="Center" Margin="8,0,0,0" Visibility="{Binding NoteShow}" ToolTip="{Binding Notes}"/>
        <Border DockPanel.Dock="Right" Visibility="{Binding SurvShow}" VerticalAlignment="Center" CornerRadius="10" BorderThickness="1.5" BorderBrush="{Good}" Padding="8,1,9,2" Margin="8,0,0,0">
          <TextBlock Text="{Binding Fate}" Foreground="{Good}" FontSize="12" FontWeight="SemiBold"/>
        </Border>
        <Border DockPanel.Dock="Right" Visibility="{Binding LostShow}" VerticalAlignment="Center" CornerRadius="10" BorderThickness="1.5" BorderBrush="{Soft}" Opacity="0.85" Padding="8,1,9,2" Margin="8,0,0,0">
          <TextBlock Text="{Binding Fate}" Foreground="{Soft}" FontSize="12" FontWeight="SemiBold"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock Text="{Binding Name}" FontWeight="SemiBold" FontSize="15" TextTrimming="CharacterEllipsis"/>
          <TextBlock Text="{Binding Info}" Foreground="{Soft}" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
        </StackPanel>
      </DockPanel>
    </DataTemplate>
    <DataTemplate x:Key="PanelTemplate">
      <StackPanel Margin="0,1,0,1">
        <DockPanel>
          <TextBlock DockPanel.Dock="Right" Text="{Binding Count}" Foreground="{Soft}" FontSize="12" VerticalAlignment="Bottom" Margin="8,0,0,1"/>
          <TextBlock Text="{Binding Name}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
        <TextBlock Text="{Binding Sub}" Foreground="{Soft}" FontSize="12" TextTrimming="CharacterEllipsis"/>
        <ProgressBar Value="{Binding Done, Mode=OneWay}" Maximum="1" Margin="0,5,0,1" Visibility="{Binding BarShow}" ToolTip="{Binding BarTip}"/>
      </StackPanel>
    </DataTemplate>
  </Window.Resources>
  <DockPanel x:Name="Root">
    <Border DockPanel.Dock="Top" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,0,0,1" Padding="18,12">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnExport" Content="Export..." ToolTip="The passengers as a spreadsheet"/>
          <Button x:Name="BtnBackup" Content="Backup..." ToolTip="Save or restore your stars and notes"/>
          <Button x:Name="BtnView" Style="{StaticResource Accent}" Margin="0" MinWidth="130" ToolTip="Switch between the list and the survival stats (Ctrl+T)">
            <StackPanel Orientation="Horizontal"><TextBlock x:Name="BtnViewIcon" Text="&#xE9D2;" FontFamily="Segoe MDL2 Assets" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBlock x:Name="BtnViewText" Text="Stats"/></StackPanel>
          </Button>
        </StackPanel>
        <StackPanel Orientation="Horizontal">
          <Image x:Name="ImgLogo" Width="34" Height="34" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="Titanic Passenger Explorer" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock x:Name="TxtSummary" Foreground="{Soft}" FontSize="12"/>
          </StackPanel>
        </StackPanel>
      </DockPanel>
    </Border>
    <Border DockPanel.Dock="Bottom" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="18,10">
      <DockPanel VerticalAlignment="Center">
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnSettings" Content="Settings" Style="{StaticResource Small}"/>
          <Button x:Name="BtnHelp" Content="Help" Style="{StaticResource Small}"/>
          <Button x:Name="BtnAbout" Content="About" Style="{StaticResource Small}" Margin="0"/>
        </StackPanel>
        <!-- Shown while the passengers' photos are being fetched in the background -->
        <StackPanel x:Name="PhotoProgress" DockPanel.Dock="Left" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,18,0" Visibility="Collapsed"
                    ToolTip="Photos of the passengers who have one on Wikimedia Commons are fetched once, one a second, and kept on this PC. Settings can turn this off.">
          <TextBlock Text="&#xEB9F;" FontFamily="Segoe MDL2 Assets" FontSize="14" Foreground="{Accent}" VerticalAlignment="Center" Margin="0,0,8,0"/>
          <TextBlock x:Name="TxtPhotoLoad" VerticalAlignment="Center" Foreground="{Ink}"/>
          <Grid x:Name="PhotoBarBox" Width="120" Height="5" Margin="12,1,0,0" VerticalAlignment="Center">
            <Border Background="{Band}" CornerRadius="2.5"/>
            <Border x:Name="PhotoBar" Background="{Accent}" CornerRadius="2.5" HorizontalAlignment="Left" Width="0"/>
          </Grid>
        </StackPanel>
        <TextBlock x:Name="TxtStatus" VerticalAlignment="Center" TextWrapping="Wrap" Foreground="{Soft}" Margin="0,0,16,0"/>
      </DockPanel>
    </Border>
    <Grid Margin="16,14,16,14">
      <Grid.ColumnDefinitions><ColumnDefinition Width="240"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="360"/></Grid.ColumnDefinitions>

      <!-- Women and men, age, and the classes, ports and lifeboats -->
      <Border Style="{StaticResource Card}" Padding="6">
        <ScrollViewer x:Name="LeftScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel>
          <StackPanel Margin="10,8,10,4">
            <TextBlock Text="Narrow it down" Foreground="{Accent}" FontWeight="SemiBold" FontSize="12" Margin="0,0,0,2"/>
            <ComboBox x:Name="CmbSex" ToolTip="Women and girls, or men and boys"/>
            <ComboBox x:Name="CmbAge" Margin="0,6,0,0" ToolTip="Age"/>
            <TextBlock Text="Only show people" Foreground="{Accent}" FontWeight="SemiBold" FontSize="12" Margin="0,12,0,2"/>
            <ItemsControl x:Name="LstOnly" Focusable="False">
              <ItemsControl.ItemTemplate><DataTemplate>
                <DockPanel Margin="0,2,0,0" ToolTip="{Binding Tip}">
                  <TextBlock DockPanel.Dock="Right" Text="{Binding Count}" Foreground="{Soft}" FontSize="12" VerticalAlignment="Center" Margin="6,0,0,0"/>
                  <CheckBox Content="{Binding Name}" Tag="{Binding Key}" IsChecked="{Binding On, Mode=OneWay}" FontSize="13"/>
                </DockPanel>
              </DataTemplate></ItemsControl.ItemTemplate>
            </ItemsControl>
            <Button x:Name="BtnClearAll" Content="Clear all" Style="{StaticResource Small}" Margin="0,8,0,0" HorizontalAlignment="Left" IsEnabled="False" ToolTip="Show everyone again: empty the find boxes and filters, and go back to Everyone and All the passengers"/>
            <Border Height="1" Background="{Line}" Margin="0,10,0,0"/>
          </StackPanel>
          <!-- No scroller of its own: the whole left column scrolls as one -->
          <ListBox x:Name="LstPanel" BorderThickness="0" Background="Transparent" ItemTemplate="{StaticResource PanelTemplate}">
            <ListBox.Template><ControlTemplate TargetType="ListBox"><ItemsPresenter/></ControlTemplate></ListBox.Template>
            <ListBox.GroupStyle>
              <GroupStyle>
                <GroupStyle.HeaderTemplate>
                  <DataTemplate><TextBlock Text="{Binding Name}" Foreground="{Accent}" FontWeight="SemiBold" FontSize="12" Margin="10,12,10,4"/></DataTemplate>
                </GroupStyle.HeaderTemplate>
              </GroupStyle>
            </ListBox.GroupStyle>
          </ListBox>
        </StackPanel>
        </ScrollViewer>
      </Border>

      <!-- The list -->
      <DockPanel Grid.Column="2">
        <ListBox x:Name="LstTabs" DockPanel.Dock="Top" BorderThickness="0" Background="Transparent" Margin="0,0,0,6" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
          <ListBox.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ListBox.ItemsPanel>
          <ListBox.ItemContainerStyle>
            <Style TargetType="ListBoxItem">
              <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="FontSize" Value="14.5"/>
              <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
                <Border x:Name="P" Background="Transparent" CornerRadius="6" Padding="9,5,9,3" Margin="0,0,2,4">
                  <StackPanel>
                    <ContentPresenter Margin="0,0,0,4"/>
                    <Border x:Name="U" Height="3" CornerRadius="2" Background="Transparent"/>
                  </StackPanel>
                </Border>
                <ControlTemplate.Triggers>
                  <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="P" Property="Background" Value="{Hover}"/></Trigger>
                  <Trigger Property="IsSelected" Value="True"><Setter Property="FontWeight" Value="SemiBold"/><Setter TargetName="U" Property="Background" Value="{Accent}"/><Setter TargetName="P" Property="Background" Value="{Card}"/></Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate></Setter.Value></Setter>
            </Style>
          </ListBox.ItemContainerStyle>
          <ListBox.ItemTemplate><DataTemplate>
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="{Binding Name}"/>
              <TextBlock Text="{Binding Count}" FontSize="12" FontWeight="Normal" Foreground="{Ink}" Opacity="0.7" VerticalAlignment="Center" Margin="6,1,0,0"/>
            </StackPanel>
          </DataTemplate></ListBox.ItemTemplate>
        </ListBox>
        <DockPanel DockPanel.Dock="Top" Margin="0,0,0,8">
          <Button x:Name="BtnClearFind" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" VerticalAlignment="Center" IsEnabled="False" ToolTip="Empty the find box"/>
          <Grid>
            <TextBox x:Name="TxtFind" Height="32" ToolTip="Show only people with all these words in their name, ticket, cabin, home, lifeboat or your notes (Ctrl+F)"/>
            <StackPanel x:Name="TxtFindHint" Orientation="Horizontal" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False">
              <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="{Soft}" VerticalAlignment="Center" Margin="0,1,8,0"/>
              <TextBlock Text="Find a name, ticket, cabin, place or lifeboat" Foreground="{Soft}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
          </Grid>
        </DockPanel>
        <DockPanel DockPanel.Dock="Top" Margin="0,0,0,10">
          <ComboBox x:Name="CmbSort" DockPanel.Dock="Right" Width="168" Margin="14,0,0,0" ToolTip="Sort"/>
          <Button x:Name="BtnClearSurname" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" VerticalAlignment="Center" IsEnabled="False" ToolTip="Empty the surname box"/>
          <Grid>
            <TextBox x:Name="TxtSurname" Height="32" ToolTip="Show only people with this surname, and married women whose maiden name it was"/>
            <StackPanel x:Name="TxtSurnameHint" Orientation="Horizontal" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False">
              <TextBlock Text="&#xE77B;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="{Soft}" VerticalAlignment="Center" Margin="0,1,8,0"/>
              <TextBlock Text="Find my surname" Foreground="{Soft}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
          </Grid>
        </DockPanel>
        <Border Style="{StaticResource Card}" Padding="8">
          <Grid>
            <StackPanel x:Name="EmptyPanel" Margin="12,10" Visibility="Collapsed">
              <TextBlock x:Name="TxtEmpty" Foreground="{Soft}" TextWrapping="Wrap"/>
            </StackPanel>
            <ListBox x:Name="LstPeople" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                     ItemTemplate="{StaticResource RowTemplate}" VirtualizingPanel.IsVirtualizing="True" VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.ScrollUnit="Pixel">
              <ListBox.GroupStyle>
                <GroupStyle>
                  <GroupStyle.HeaderTemplate>
                    <DataTemplate>
                      <DockPanel Margin="10,14,10,6">
                        <TextBlock DockPanel.Dock="Right" Foreground="{Soft}" FontSize="12" VerticalAlignment="Bottom">
                          <TextBlock.Style><Style TargetType="TextBlock">
                            <Setter Property="Text" Value="{Binding ItemCount, StringFormat={}{0} people}"/>
                            <Style.Triggers>
                              <DataTrigger Binding="{Binding ItemCount}" Value="1"><Setter Property="Text" Value="1 person"/></DataTrigger>
                            </Style.Triggers>
                          </Style></TextBlock.Style>
                        </TextBlock>
                        <TextBlock Text="{Binding Name}" Foreground="{Accent}" FontWeight="SemiBold" FontSize="13"/>
                      </DockPanel>
                    </DataTemplate>
                  </GroupStyle.HeaderTemplate>
                </GroupStyle>
              </ListBox.GroupStyle>
            </ListBox>
            <ScrollViewer x:Name="StatsPanel" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
              <StackPanel x:Name="StatsHost" Margin="14,6,18,14"/>
            </ScrollViewer>
          </Grid>
        </Border>
      </DockPanel>

      <!-- Details -->
      <Border Grid.Column="4" Style="{StaticResource Card}">
        <Grid Margin="18,14,8,14">
          <TextBlock x:Name="TxtPick" Text="Pick a passenger to see their class, age, ticket, fare, cabin, family aboard and what happened to them." Foreground="{Soft}" TextWrapping="Wrap" Margin="0,0,10,0"/>
          <ScrollViewer x:Name="DetailPanel" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
            <StackPanel Margin="0,0,10,0">
              <DockPanel>
                <Grid x:Name="DtPicBox" DockPanel.Dock="Left" Width="76" Height="76" Margin="0,2,14,0" VerticalAlignment="Top" Cursor="Hand" ToolTip="Add a picture of this passenger">
                  <Ellipse Fill="{Band}"/>
                  <TextBlock Text="&#xE77B;" FontFamily="Segoe MDL2 Assets" FontSize="30" Foreground="{Accent}" Opacity="0.55" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  <Ellipse x:Name="DtPicture"/>
                </Grid>
                <StackPanel>
                  <TextBlock x:Name="DtHead" Foreground="{Accent}" FontSize="12" FontWeight="SemiBold" TextWrapping="Wrap"/>
                  <TextBlock x:Name="DtTitle" FontSize="21" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,2,0,0"/>
                  <TextBlock x:Name="DtWho" Foreground="{Soft}" TextWrapping="Wrap" Margin="0,2,0,0"/>
                </StackPanel>
              </DockPanel>
              <TextBlock x:Name="DtCredit" FontSize="11.5" Foreground="{Soft}" TextWrapping="Wrap" Margin="0,6,0,0" Visibility="Collapsed"><Hyperlink x:Name="DtCreditLink" Foreground="{Soft}" ToolTip="Open the photo's page on Wikimedia Commons (its author and licence)"><Run x:Name="DtCreditText"/></Hyperlink></TextBlock>
              <Border x:Name="DtFateBox" CornerRadius="8" BorderThickness="1.5" Padding="12,9" Margin="0,12,0,0">
                <TextBlock x:Name="DtFate" TextWrapping="Wrap" LineHeight="20"/>
              </Border>
              <TextBlock x:Name="DtFacts" TextWrapping="Wrap" LineHeight="22" Margin="0,12,0,0"/>
              <TextBlock x:Name="DtWiki" TextWrapping="Wrap" Margin="0,6,0,0" Visibility="Collapsed"><Hyperlink x:Name="DtWikiLink" Foreground="{Accent}" ToolTip="Open this passenger's page on English Wikipedia in your web browser"><Run Text="Read about them on Wikipedia"/></Hyperlink></TextBlock>
              <StackPanel x:Name="DtTicketBox">
                <TextBlock x:Name="DtTicketHead" Text="On the same ticket" Style="{StaticResource Section}"/>
                <ItemsControl x:Name="DtTicket">
                  <ItemsControl.ItemTemplate><DataTemplate>
                    <Button Tag="{Binding Id}" Cursor="Hand" Margin="0,0,0,2" Padding="8,5" HorizontalContentAlignment="Left" ToolTip="Go to this passenger">
                      <Button.Template><ControlTemplate TargetType="Button">
                        <Border x:Name="B" Background="Transparent" CornerRadius="6" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Stretch"/></Border>
                        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger></ControlTemplate.Triggers>
                      </ControlTemplate></Button.Template>
                      <DockPanel>
                        <TextBlock DockPanel.Dock="Right" Text="{Binding Fate}" Foreground="{Soft}" FontSize="12" VerticalAlignment="Center" Margin="10,0,0,0"/>
                        <TextBlock Text="{Binding Name}" Foreground="{Accent}" TextTrimming="CharacterEllipsis"/>
                      </DockPanel>
                    </Button>
                  </DataTemplate></ItemsControl.ItemTemplate>
                </ItemsControl>
              </StackPanel>

              <TextBlock Text="My notes" Style="{StaticResource Section}"/>
              <Border CornerRadius="8" Background="{Band}" Padding="12,0,12,10" Margin="0,0,0,8">
                <CheckBox x:Name="DtStar" Content="Star this passenger" FontWeight="SemiBold"/>
              </Border>
              <WrapPanel Margin="0,0,0,8">
                <Button x:Name="BtnPicture" Content="Add a picture..." Style="{StaticResource Small}" Margin="0,0,6,0" ToolTip="A photo of this passenger from your own collection, or one you're allowed to use: the top middle of it is shown in a circle"/>
                <Button x:Name="BtnNoPicture" Content="Clear picture" Style="{StaticResource Small}" Margin="0" ToolTip="Take this passenger's picture off"/>
              </WrapPanel>
              <TextBox x:Name="DtNotes" MinHeight="110" TextWrapping="Wrap" AcceptsReturn="True" VerticalContentAlignment="Top" Padding="8,6" VerticalScrollBarVisibility="Auto" MaxHeight="240"/>
            </StackPanel>
          </ScrollViewer>
        </Grid>
      </Border>
    </Grid>
  </DockPanel>
</Window>
'@

function Set-Status([string]$Text, [string]$Tone = 'Soft') {
    $ui = $script:UI
    if (-not $ui) { return }
    $ui.TxtStatus.Text = $Text
    $ui.TxtStatus.Foreground = Get-Brush $Tone
}

function Invoke-Safely([scriptblock]$Action) {
    try { & $Action }
    catch {
        Write-AppLog "Error: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
        [void](Show-AppMessage "Something went wrong:`n`n$($_.Exception.Message)")
    }
}

function Get-FateShort($Person) {
    if ($Person.Survived) { if ($Person.Boats.Count) { return "Survived · $($Person.Boats -join '/')" }; return 'Survived' }
    if ($Person.Body) { return "Lost · body $($Person.Body)" }
    return 'Lost'
}

function New-Row($Person) {
    <# What one line of the list shows. #>
    $p = $Person
    $m = Find-Mark $p.Id
    $who = if ($p.AgeText) { "$($p.Who), $($p.AgeText)" } else { $p.Who }
    $info = @($who, $(if ($p.PortName) { "boarded at $($p.PortName)" } else { '' }), $p.Home) | Where-Object { $_ }
    return [pscustomobject]@{
        Person = $p; Id = $p.Id; Name = $p.Shown; Info = ($info -join '  ·  '); Group = ''
        ClassNo = $script:ClassShort[$p.Class]; ClassName = $script:ClassNames[$p.Class]
        Fate = (Get-FateShort $p); SurvShow = $(if ($p.Survived) { 'Visible' } else { 'Collapsed' }); LostShow = $(if ($p.Survived) { 'Collapsed' } else { 'Visible' })
        Star = [bool]($m -and $m.Star)
        Notes = $(if ($m -and $m.Notes) { $m.Notes } else { $null }); NoteShow = $(if ($m -and $m.Notes) { 'Visible' } else { 'Collapsed' })
        Picture = $(if ($m -and $m.Picture) { Get-PictureBrush $m.Picture } else { $op = Get-OnlinePhoto $p; if ($op) { Get-ImageBrush $op.Path } else { $null } })
    }
}

function Get-Row($Person) {
    if (-not $script:RowCache.ContainsKey($Person.Id)) { $script:RowCache[$Person.Id] = New-Row $Person }
    return $script:RowCache[$Person.Id]
}

function Test-InPanel($Person, [string]$Key) {
    <# The list on the left: everyone (All), a class (C1), a port (PS) or a lifeboat (B:13). #>
    if ($Key -eq 'All') { return $true }
    if ($Key -match '^C(\d)$') { return ($Person.Class -eq [int]$Matches[1]) }
    if ($Key -match '^P(.?)$') { return ($Person.Port -eq $Matches[1]) }
    if ($Key -match '^B:(.+)$') { return ($Person.Boats -contains $Matches[1]) }
    return $true
}

function Test-InTab($Person, [string]$Tab) {
    switch ($Tab) {
        'Saved' { return $Person.Survived }
        'Lost'  { return -not $Person.Survived }
        'Mine'  { return (Test-Mine $Person) }
        default { return $true }
    }
}

# "Only show people": a separate set of ticks. Each one narrows the list further, together with everything else.
$script:OnlyOptions = @(
    @{ Key = 'Picture'; Name = 'With a picture';          Tip = 'Your own picture, or a photo on Wikimedia Commons (when photos are on in Settings)' }
    @{ Key = 'Body';    Name = 'Body recovered';          Tip = 'Their body was found and given a number' }
    @{ Key = 'Wiki';    Name = 'Has a Wikipedia page';    Tip = 'Well-known people with a page on English Wikipedia' }
    @{ Key = 'Cabin';   Name = 'Cabin known';             Tip = 'Their cabin number is in the list' }
)
$script:Only = @{}

function Set-OnlyFlags {
    <# The ticks that never change for a passenger (Picture is worked out each time in Get-Picked). #>
    foreach ($p in $script:People) {
        $p.OnlyFlags = @{
            Body   = [bool]$p.Body
            Wiki   = $script:WikiPage.ContainsKey($p.Id)
            Cabin  = [bool]$p.Cabin
        }
    }
}

function Update-OnlyList([hashtable]$Counts) {
    <# The ticks, each with how many of the people picked so far (before the ticks) it would show. #>
    $items = foreach ($o in $script:OnlyOptions) {
        [pscustomobject]@{ Key = $o.Key; Name = $o.Name; Tip = $o.Tip; On = [bool]$script:Only[$o.Key]; Count = ([int]$Counts[$o.Key]).ToString('N0', $script:UK) }
    }
    $script:UI.LstOnly.ItemsSource = @($items)
}

function Test-Filters($Person, [string[]]$Words, [string]$Surname) {
    <# The find boxes, women and men, and age. #>
    if ($script:Sex -and $Person.Sex -ne $script:Sex) { return $false }
    if ($script:Age -and $Person.AgeBand -ne $script:Age) { return $false }
    if ($Surname -and $Person.Surname -ne $Surname -and $Person.Maiden -ne $Surname -and -not $Person.Surname.EndsWith(" $Surname", [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if ($Words.Count) {
        $hay = $Person.FindText
        $m = Find-Mark $Person.Id
        if ($m -and $m.Notes) { $hay = "$hay $($m.Notes)" }
        if (-not (Test-Words $hay $Words)) { return $false }
    }
    return $true
}

function Get-Picked {
    <# Everyone who passes the list on the left, the find boxes, the filters and the Only show ticks (not the tab).
       Also counts, for each tick, how many of those (before the ticks) it would show. #>
    $words = @($script:UI.TxtFind.Text -split '\s+' | Where-Object { $_ })
    $surname = $script:UI.TxtSurname.Text.Trim()
    $on = @($script:OnlyOptions | Where-Object { $script:Only[$_.Key] } | ForEach-Object { $_.Key })
    $keys = @($script:OnlyOptions | ForEach-Object { $_.Key })
    $counts = @{}; foreach ($k in $keys) { $counts[$k] = 0 }
    $photos = Test-PhotosOn
    $out = New-Object System.Collections.ArrayList
    foreach ($p in $script:People) {
        if (-not (Test-InPanel $p $script:Panel)) { continue }
        if (-not (Test-Filters $p $words $surname)) { continue }
        # Inline rather than Test-Only for each tick: this runs for every passenger on every change
        $f = $p.OnlyFlags
        $m = $script:Marks[$p.Id]
        $f['Picture'] = [bool](($m -and $m.Picture) -or ($photos -and (Test-HasPhoto $p.Id)))
        $keep = $true
        foreach ($k in $keys) {
            if ($f[$k]) { $counts[$k]++ } elseif ($on -contains $k) { $keep = $false }
        }
        if ($keep) { [void]$out.Add($p) }
    }
    $script:OnlyCounts = $counts
    return , $out
}

function Get-GroupName($Person) {
    switch ($script:Settings.Sort) {
        'Class' { return $script:ClassNames[$Person.Class] }
        'Age'   { return $Person.AgeBand }
        'Fare'  {
            $f = $Person.Fare
            if ($null -eq $f) { return 'Fare not known' }
            if ($f -ge 100) { return '£100 and over' }
            if ($f -ge 30) { return '£30 to £99' }
            if ($f -ge 10) { return '£10 to £29' }
            return 'Under £10'
        }
        default {
            $c = $Person.NameKey.Substring(0, 1).ToUpperInvariant()
            if ($c -match '[A-Z]') { return $c }
            return '#'
        }
    }
}

function Get-Sorted([object[]]$List) {
    switch ($script:Settings.Sort) {
        'Class' { return @($List | Sort-Object Class, NameKey) }
        'Age'   { return @($List | Sort-Object @{ Expression = { if ($null -eq $_.Age) { 999 } else { $_.Age } } }, NameKey) }
        'Fare'  { return @($List | Sort-Object @{ Expression = { if ($null -eq $_.Fare) { -1 } else { $_.Fare } }; Descending = $true }, NameKey) }
        default { return @($List | Sort-Object NameKey) }
    }
}

function New-PanelItem([string]$Section, [string]$Key, [string]$Name, [object[]]$Set, [switch]$Boat) {
    $n = @($Set).Count
    $saved = @($Set | Where-Object { $_.Survived }).Count
    $pc = if ($n) { [Math]::Round(100 * $saved / $n) } else { 0 }
    $sub = if ($Boat) { $(if ($n -eq 1) { '1 passenger aboard' } else { "$n passengers aboard" }) } else { '{0} people  ·  {1} survived' -f $n.ToString('N0', $script:UK), $saved.ToString('N0', $script:UK) }
    return [pscustomobject]@{ Section = $Section; Key = $Key; Name = $Name; Sub = $sub; Count = $(if ($Boat) { '' } else { "$pc% survived" })
        Done = $(if ($n) { $saved / $n } else { 0 }); BarShow = $(if ($Boat) { 'Collapsed' } else { 'Visible' }); BarTip = "$saved of $n survived" }
}

function Initialize-Panel {
    <# The list on the left doesn't change: everyone, the classes, the ports and the lifeboats. #>
    $all = @($script:People.ToArray())
    $items = New-Object System.Collections.ArrayList
    [void]$items.Add((New-PanelItem 'Everyone' 'All' 'All passengers' $all))
    foreach ($c in 1, 2, 3) { [void]$items.Add((New-PanelItem 'Class' "C$c" $script:ClassNames[$c] @($all | Where-Object { $_.Class -eq $c }))) }
    foreach ($k in $script:Ports.Keys) { [void]$items.Add((New-PanelItem 'Boarded at' "P$k" $script:Ports[$k].Name @($all | Where-Object { $_.Port -eq $k }))) }
    $boats = @($all | ForEach-Object { $_.Boats } | Sort-Object -Unique)
    $boats = @($boats | Sort-Object @{ Expression = { if ($_ -match '^\d+$') { [int]$_ } else { 100 + [int][char]$_[0] } } })
    foreach ($b in $boats) {
        $nm = if ($b -match '^\d+$') { "Lifeboat $b" } else { "Collapsible $b" }
        [void]$items.Add((New-PanelItem 'Lifeboats' "B:$b" $nm @($all | Where-Object { $_.Boats -contains $b }) -Boat))
    }
    $script:PanelItems = $items
    $view = [Windows.Data.CollectionViewSource]::GetDefaultView($items)
    $view.GroupDescriptions.Add((New-Object Windows.Data.PropertyGroupDescription 'Section'))
    $script:PanelLoading = $true
    $script:UI.LstPanel.ItemsSource = $view
    $script:UI.LstPanel.SelectedItem = @($items | Where-Object { $_.Key -eq $script:Panel })[0]
    $script:PanelLoading = $false
    $saved = @($all | Where-Object { $_.Survived }).Count
    $script:UI.TxtSummary.Text = '{0} passengers  ·  {1} survived ({2}%)  ·  {3} lost  ·  RMS Titanic, April 1912' -f $all.Count.ToString('N0', $script:UK), $saved, [Math]::Round(100 * $saved / $all.Count), ($all.Count - $saved)
}

function Update-Tabs([object[]]$Picked) {
    $tabs = @(@{ Key = 'All'; Name = 'Everyone' }, @{ Key = 'Saved'; Name = 'Survived' }, @{ Key = 'Lost'; Name = 'Lost' }, @{ Key = 'Mine'; Name = 'My people' })
    $items = foreach ($t in $tabs) {
        $n = @($Picked | Where-Object { Test-InTab $_ $t.Key }).Count
        if ($t.Key -eq 'Mine' -and -not $n -and $script:Tab -ne 'Mine' -and -not @($script:Marks.Values | Where-Object { $_.Star -or $_.Notes }).Count) { continue }
        [pscustomobject]@{ Key = $t.Key; Name = $t.Name; Count = $n.ToString('N0', $script:UK) }
    }
    $items = @($items)
    if (-not @($items | Where-Object { $_.Key -eq $script:Tab }).Count) { $script:Tab = 'All' }
    $script:TabsLoading = $true
    $script:UI.LstTabs.ItemsSource = $items
    $script:UI.LstTabs.SelectedItem = @($items | Where-Object { $_.Key -eq $script:Tab })[0]
    $script:TabsLoading = $false
}

function Test-AnyFilter {
    $ui = $script:UI
    return [bool]($ui.TxtFind.Text -or $ui.TxtSurname.Text -or $script:Sex -or $script:Age -or @($script:Only.Values | Where-Object { $_ }).Count -or $script:Panel -ne 'All' -or $script:Tab -ne 'All')
}

function Show-People {
    <# Fills the list (or the stats). -Keep keeps the picked passenger (and scrolls back to them). #>
    param([switch]$Keep)
    $ui = $script:UI
    $keepId = if ($Keep -and $ui.LstPeople.SelectedItem) { $ui.LstPeople.SelectedItem.Id } else { $null }
    $picked = Get-Picked
    $script:Picked = $picked
    Update-OnlyList $script:OnlyCounts
    Update-Tabs $picked
    $rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
    foreach ($p in (Get-Sorted @($picked | Where-Object { Test-InTab $_ $script:Tab }))) {
        $r = Get-Row $p
        $r.Group = Get-GroupName $p
        $rows.Add($r)
    }
    $script:Rows = $rows
    $script:Loading = $true
    $view = [Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    $view.GroupDescriptions.Add((New-Object Windows.Data.PropertyGroupDescription 'Group'))
    $ui.LstPeople.ItemsSource = $view
    $script:Loading = $false
    $ui.BtnClearAll.IsEnabled = Test-AnyFilter
    $stats = ($script:Settings.View -eq 'Stats')
    $has = $rows.Count -gt 0
    $ui.LstPeople.Visibility = if ($has -and -not $stats) { 'Visible' } else { 'Collapsed' }
    $ui.EmptyPanel.Visibility = if ($has -or $stats) { 'Collapsed' } else { 'Visible' }
    $ui.StatsPanel.Visibility = if ($stats) { 'Visible' } else { 'Collapsed' }
    $ui.BtnViewText.Text = if ($stats) { 'Show list' } else { 'Stats' }
    $ui.BtnViewIcon.Text = if ($stats) { [string][char]0xE8FD } else { [string][char]0xE9D2 }
    $ui.TxtEmpty.Text = if ($ui.TxtFind.Text.Trim() -or $ui.TxtSurname.Text.Trim()) { 'Nobody here matches what you typed. Clear the find boxes (or Clear all) to see everyone.' }
                        elseif ($script:Tab -eq 'Mine') { 'No one starred, with notes or with a picture yet. Click the star on a row (or press Space) to star someone.' }
                        else { 'Nobody here. Clear all shows everyone again.' }
    if ($stats) { Show-Stats $picked }
    if ($keepId) {
        $r = @($rows | Where-Object { $_.Id -eq $keepId })[0]
        if ($r) { $ui.LstPeople.SelectedItem = $r; $ui.LstPeople.ScrollIntoView($r) }
    }
    Show-Detail
}

function Update-Row($Person) {
    <# After a star or note: redraw that row in place (the list doesn't jump) and the tab counts. #>
    $ui = $script:UI
    $new = New-Row $Person
    $script:RowCache[$Person.Id] = $new
    for ($i = 0; $i -lt $script:Rows.Count; $i++) {
        if ($script:Rows[$i].Id -ne $Person.Id) { continue }
        $wasPicked = ($ui.LstPeople.SelectedItem -and $ui.LstPeople.SelectedItem.Id -eq $Person.Id)
        $new.Group = $script:Rows[$i].Group
        $script:Loading = $true
        $script:Rows[$i] = $new
        if ($wasPicked) { $ui.LstPeople.SelectedItem = $new }
        $script:Loading = $false
        break
    }
    Update-Tabs $script:Picked
}

function Get-SelectedPerson { $r = $script:UI.LstPeople.SelectedItem; if ($r) { return $r.Person } else { return $null } }

function Get-FamilyText($Person) {
    $bits = @()
    if ($Person.SibSp) { $bits += $(if ($Person.SibSp -eq 1) { '1 brother, sister, husband or wife' } else { "$($Person.SibSp) brothers, sisters, husbands or wives" }) }
    if ($Person.Parch) { $bits += $(if ($Person.Parch -eq 1) { '1 parent or child' } else { "$($Person.Parch) parents or children" }) }
    if (-not $bits.Count) { return 'none in the list (travelling without close family)' }
    return ($bits -join ' and ')
}

function Show-Detail {
    $ui = $script:UI
    $p = Get-SelectedPerson
    if (-not $p) { $ui.DetailPanel.Visibility = 'Collapsed'; $ui.TxtPick.Visibility = 'Visible'; $script:NotesFor = $null; return }
    $ui.DetailPanel.Visibility = 'Visible'; $ui.TxtPick.Visibility = 'Collapsed'
    $m = Find-Mark $p.Id
    $script:DetailLoading = $true
    try {
        $ui.DtHead.Text = "$($script:ClassNames[$p.Class]) passenger" + $(if ($p.Ticket) { "  ·  Ticket $($p.Ticket)" } else { '' })
        $ui.DtTitle.Text = $p.Shown
        $ui.DtWho.Text = (@($(if ($p.AgeText) { "$($p.Who), $($p.AgeText)" } else { "$($p.Who), age not known" }), $(if ($p.Home) { $p.Home } else { '' })) | Where-Object { $_ }) -join '  ·  '
        if ($p.Survived) {
            $fate = 'Survived' + $(if ($p.Boats.Count) { ': left the ship in ' + (Get-BoatText $p.Boats) + $(if ($p.Boats.Count -gt 1) { ' (the records differ)' } else { '' }) + '.' } else { '. Which lifeboat isn''t known.' })
            $ui.DtFateBox.BorderBrush = Get-Brush 'Good'
        } else {
            $fate = 'Lost in the sinking.'
            if ($p.Boats.Count) { $fate = "Lost. Reached $(Get-BoatText $p.Boats), but didn't survive." }
            if ($p.Body) { $fate += " Their body was recovered: body number $($p.Body)." }
            $ui.DtFateBox.BorderBrush = Get-Brush 'Line'
        }
        $ui.DtFate.Text = $fate
        $facts = @()
        $facts += "Class: $($script:ClassNames[$p.Class])"
        $facts += 'Boarded at: ' + $(if ($p.PortName) { "$($p.PortName), $($script:Ports[$p.Port].Where), $($script:Ports[$p.Port].When)" } else { 'not recorded' })
        $facts += 'Ticket: ' + $(if ($p.Ticket) { $p.Ticket } else { 'not known' })
        $facts += 'Fare: ' + (Format-Fare $p.Fare)
        $facts += 'Cabin: ' + $(if ($p.Cabin) { $p.Cabin } else { 'not known' })
        $facts += 'Family aboard: ' + (Get-FamilyText $p)
        if ($p.Home) { $facts += "Home or heading to: $($p.Home)" }
        $ui.DtFacts.Text = $facts -join "`n"
        $wp = $script:WikiPage[$p.Id]
        $ui.DtWikiLink.NavigateUri = if ($wp) { [Uri]('https://en.wikipedia.org/wiki/' + [Uri]::EscapeDataString($wp.Replace(' ', '_'))) } else { $null }
        $ui.DtWiki.Visibility = if ($wp) { 'Visible' } else { 'Collapsed' }
        $same = @($script:ByTicket[$p.Ticket] | Where-Object { $_ -and $_.Id -ne $p.Id } | Sort-Object NameKey | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Name = $_.Shown; Fate = $(if ($_.Survived) { 'Survived' } else { 'Lost' }) } })
        $ui.DtTicket.ItemsSource = $same
        $ui.DtTicketBox.Visibility = if ($same.Count) { 'Visible' } else { 'Collapsed' }
        $ui.DtTicketHead.Text = if ($same.Count -eq 1) { 'Also on the same ticket' } else { "Also on the same ticket ($($same.Count))" }
        $ui.DtStar.IsChecked = [bool]($m -and $m.Star)
        [void](Start-PhotoLookup $p)
        Show-DetailPicture $p
        $ui.DtNotes.Text = if ($m) { $m.Notes } else { '' }
        $script:NotesFor = $p.Id
    } finally { $script:DetailLoading = $false }
}

function Show-DetailPicture($Person) {
    <# The circle at the top of the details: your own picture, else the Commons photo (with its credit), else an outline. #>
    $ui = $script:UI
    $m = Find-Mark $Person.Id
    $own = [bool]($m -and $m.Picture)
    $op = if ($own) { $null } else { Get-OnlinePhoto $Person }
    $ui.DtPicture.Fill = if ($own) { Get-PictureBrush $m.Picture } elseif ($op) { Get-ImageBrush $op.Path } else { $null }
    $ui.BtnPicture.Content = if ($own) { 'Change picture...' } else { 'Add a picture...' }
    $ui.BtnNoPicture.Visibility = if ($own) { 'Visible' } else { 'Collapsed' }
    $ui.DtPicBox.ToolTip = if ($own) { 'Your picture. Click to change it.' } elseif ($op) { 'Photo from Wikimedia Commons. Click to use a picture of your own instead.' } else { 'Add a picture of this passenger' }
    if ($op) {
        $ui.DtCreditText.Text = 'Photo: ' + ((@($op.Artist, $op.Licence) | Where-Object { $_ }) -join ', ') + ', Wikimedia Commons'
        $ui.DtCreditLink.NavigateUri = $(if ($op.Page -match '^https://') { [Uri]$op.Page } else { $null })
        $ui.DtCredit.Visibility = 'Visible'
    } elseif (-not $own -and (Test-PhotoQueued $Person.Id)) {
        $ui.DtCreditText.Text = 'Looking for a photo...'; $ui.DtCreditLink.NavigateUri = $null; $ui.DtCredit.Visibility = 'Visible'
    } else { $ui.DtCredit.Visibility = 'Collapsed' }
}

function Set-Picture($Person, [string]$File) {
    <# Add or change a passenger's picture ($File), or take it off (no $File). #>
    Save-PersonNotes
    $m = Get-Mark $Person.Id
    $old = $m.Picture
    if ($File) {
        try { $m.Picture = New-PictureFile $File $Person.Id }
        catch { [void](Show-AppMessage "That picture couldn't be read:`n`n$($_.Exception.Message)" 'Picture'); return }
    } else { $m.Picture = '' }
    if ($old -and $old -ne $m.Picture) { Remove-PictureFile $old }
    Save-Notes
    Update-Row $Person
    if ((Get-SelectedPerson) -and (Get-SelectedPerson).Id -eq $Person.Id) { Show-Detail }
    if ($File) { Set-Status "Picture added for $($Person.Shown). People with pictures are in the My people tab." 'Good' } else { Set-Status "$($Person.Shown): picture taken off." }
}

function Add-Picture {
    $p = Get-SelectedPerson
    if (-not $p) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = "Choose a picture of $($p.Shown)"; $dlg.Filter = 'Pictures|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.tif;*.tiff|All files|*.*'
    if (-not $dlg.ShowDialog($script:Window)) { return }
    Set-Picture $p $dlg.FileName
}

function Set-Star($Person, [bool]$On) {
    $m = Get-Mark $Person.Id
    $m.Star = $On
    Save-Notes
    Update-Row $Person
    if ((Get-SelectedPerson) -and (Get-SelectedPerson).Id -eq $Person.Id) { $script:DetailLoading = $true; $script:UI.DtStar.IsChecked = $On; $script:DetailLoading = $false }
    if ($On) { Set-Status "Starred $($Person.Shown). Your starred people are in the My people tab." 'Good' } else { Set-Status "$($Person.Shown): star taken off." }
}

function Save-PersonNotes {
    <# Notes are saved as you type (a moment after you stop) and when you pick someone else. #>
    if ($script:NotesTimer) { $script:NotesTimer.Stop() }
    if (-not $script:NotesFor -or $script:DetailLoading) { return }
    $text = $script:UI.DtNotes.Text
    $m = Find-Mark $script:NotesFor
    if ((-not $m -and -not $text) -or ($m -and $m.Notes -eq $text)) { return }
    $m = Get-Mark $script:NotesFor
    $m.Notes = $text
    Save-Notes
    $p = $script:ById[$script:NotesFor]
    if ($p) { $keep = $script:NotesFor; Update-Row $p; $script:NotesFor = $keep }
}

function Select-Person([string]$Id) {
    <# Go to someone (from On the same ticket). If they aren't in the list, show everyone first. #>
    Save-PersonNotes
    $ui = $script:UI
    $r = @($script:Rows | Where-Object { $_.Id -eq $Id })[0]
    if (-not $r) {
        Clear-AllFilters -NoShow
        if ($script:Settings.View -eq 'Stats') { $script:Settings.View = 'List' }
        Show-People
        $r = @($script:Rows | Where-Object { $_.Id -eq $Id })[0]
    }
    if ($r) { $ui.LstPeople.SelectedItem = $r; $ui.LstPeople.ScrollIntoView($r) }
}

function Clear-AllFilters([switch]$NoShow) {
    $ui = $script:UI
    $script:Clearing = $true
    try {
        $ui.TxtFind.Text = ''; $ui.TxtSurname.Text = ''
        $script:Sex = ''; $script:Age = ''; $ui.CmbSex.SelectedIndex = 0; $ui.CmbAge.SelectedIndex = 0
        $script:Only = @{}
        $script:Tab = 'All'; $script:Panel = 'All'
        $script:PanelLoading = $true
        $ui.LstPanel.SelectedItem = @($script:PanelItems | Where-Object { $_.Key -eq 'All' })[0]
        $script:PanelLoading = $false
    } finally { $script:Clearing = $false }
    if (-not $NoShow) { Show-People -Keep }
}

function Switch-View {
    $script:Settings.View = if ($script:Settings.View -eq 'Stats') { 'List' } else { 'Stats' }
    Show-People -Keep
}

# ---------------------------------------------------------------------------
#  Stats: who survived, as bars
# ---------------------------------------------------------------------------
function Add-StatsHead([string]$Text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $Text; $tb.FontSize = 13; $tb.FontWeight = 'SemiBold'; $tb.Foreground = Get-Brush 'Accent'; $tb.Margin = '0,18,0,6'
    [void]$script:UI.StatsHost.Children.Add($tb)
}

function Add-StatsBar([string]$Label, [object[]]$Set) {
    $n = @($Set).Count
    if (-not $n) { return }
    $saved = @($Set | Where-Object { $_.Survived }).Count
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,3,0,3'
    foreach ($w in 145, 0, 135) {
        $cd = New-Object Windows.Controls.ColumnDefinition
        $cd.Width = if ($w) { New-Object Windows.GridLength $w } else { New-Object Windows.GridLength 1, 'Star' }
        $g.ColumnDefinitions.Add($cd)
    }
    $lb = New-Object Windows.Controls.TextBlock
    $lb.Text = $Label; $lb.VerticalAlignment = 'Center'; $lb.TextTrimming = 'CharacterEllipsis'; $lb.Foreground = Get-Brush 'Ink'
    [void]$g.Children.Add($lb)
    $track = New-Object Windows.Controls.Border
    $track.Height = 16; $track.CornerRadius = 4; $track.Background = Get-Brush 'Line'; $track.ClipToBounds = $true; $track.VerticalAlignment = 'Center'
    $track.ToolTip = "$saved of $n survived; $($n - $saved) lost"
    $inner = New-Object Windows.Controls.Grid
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = New-Object Windows.GridLength ([Math]::Max(0.0001, $saved)), 'Star'
    $c2 = New-Object Windows.Controls.ColumnDefinition; $c2.Width = New-Object Windows.GridLength ([Math]::Max(0.0001, $n - $saved)), 'Star'
    $inner.ColumnDefinitions.Add($c1); $inner.ColumnDefinitions.Add($c2)
    $fill = New-Object Windows.Controls.Border
    $fill.Background = Get-Brush 'Fill'; $fill.CornerRadius = 4
    if ($saved) { [void]$inner.Children.Add($fill) }
    $track.Child = $inner
    [Windows.Controls.Grid]::SetColumn($track, 1)
    [void]$g.Children.Add($track)
    $tx = New-Object Windows.Controls.TextBlock
    $tx.Text = '{0}%  ({1} of {2})' -f [Math]::Round(100 * $saved / $n), $saved.ToString('N0', $script:UK), $n.ToString('N0', $script:UK)
    $tx.Foreground = Get-Brush 'Soft'; $tx.VerticalAlignment = 'Center'; $tx.Margin = '10,0,0,0'; $tx.FontSize = 12.5
    [Windows.Controls.Grid]::SetColumn($tx, 2)
    [void]$g.Children.Add($tx)
    [void]$script:UI.StatsHost.Children.Add($g)
}

function Show-Stats([object[]]$Picked) {
    $host_ = $script:UI.StatsHost
    $host_.Children.Clear()
    $set = @($Picked)
    $title = New-Object Windows.Controls.TextBlock
    $title.FontSize = 18; $title.TextWrapping = 'Wrap'; $title.FontWeight = 'SemiBold'; $title.Foreground = Get-Brush 'Ink'; $title.Margin = '0,4,0,2'
    $title.Text = if ($set.Count -eq $script:People.Count) { 'Who survived: all the passengers' } else { 'Who survived: the {0} people picked' -f $set.Count.ToString('N0', $script:UK) }
    [void]$host_.Children.Add($title)
    $sub = New-Object Windows.Controls.TextBlock
    $sub.Text = 'The coloured part of each bar is the people who survived. Stats count the people picked on the left and with the find boxes and filters (not the Survived and Lost tabs).'
    $sub.Foreground = Get-Brush 'Soft'; $sub.TextWrapping = 'Wrap'; $sub.FontSize = 12.5
    [void]$host_.Children.Add($sub)
    if (-not $set.Count) {
        $none = New-Object Windows.Controls.TextBlock
        $none.Text = 'Nobody is picked. Clear all shows everyone again.'; $none.Foreground = Get-Brush 'Soft'; $none.Margin = '0,16,0,0'
        [void]$host_.Children.Add($none); return
    }
    Add-StatsHead 'Everyone picked'
    Add-StatsBar 'All of them' $set
    Add-StatsHead 'By class'
    foreach ($c in 1, 2, 3) { Add-StatsBar $script:ClassNames[$c] @($set | Where-Object { $_.Class -eq $c }) }
    Add-StatsHead 'Women and men'
    Add-StatsBar 'Women and girls' @($set | Where-Object { $_.Sex -eq 'female' })
    Add-StatsBar 'Men and boys' @($set | Where-Object { $_.Sex -eq 'male' })
    Add-StatsHead 'By age'
    foreach ($b in $script:AgeBands) { Add-StatsBar $b @($set | Where-Object { $_.AgeBand -eq $b }) }
    Add-StatsHead 'Class, women and men'
    foreach ($c in 1, 2, 3) {
        Add-StatsBar "$($script:ClassNames[$c]) women" @($set | Where-Object { $_.Class -eq $c -and $_.Sex -eq 'female' })
        Add-StatsBar "$($script:ClassNames[$c]) men" @($set | Where-Object { $_.Class -eq $c -and $_.Sex -eq 'male' })
    }
    Add-StatsHead 'Where they boarded'
    foreach ($k in $script:Ports.Keys) { Add-StatsBar $script:Ports[$k].Name @($set | Where-Object { $_.Port -eq $k }) }
    Add-StatsBar 'Not recorded' @($set | Where-Object { -not $_.Port })
    Add-StatsHead 'Lifeboats and bodies'
    $inBoat = @($set | Where-Object { $_.Boats.Count }).Count
    $lost = @($set | Where-Object { -not $_.Survived }).Count
    $bodies = @($set | Where-Object { $_.Body }).Count
    $tb = New-Object Windows.Controls.TextBlock
    $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 21; $tb.Foreground = Get-Brush 'Ink'
    $tb.Text = "$inBoat of them have a lifeboat recorded in the list.`n" + $(if ($lost) { "Of the $lost who were lost, $bodies have a body number: their bodies were recovered and identified." } else { 'None of them were lost.' })
    [void]$host_.Children.Add($tb)
}

function New-MenuResource([Windows.FrameworkElement]$Anchor) {
    <# A pop-up isn't inside the window, so it gets the window's styles this way. #>
    $rd = New-Object Windows.ResourceDictionary
    $win = [Windows.Window]::GetWindow($Anchor)
    if ($win) { $rd.MergedDictionaries.Add($win.Resources) }
    return $rd
}

function Show-MenuOn([Windows.Controls.Button]$Button, [object[]]$Items) {
    <# A small menu under a button: pairs of 'Text', { action }. #>
    $menu = New-Object Windows.Controls.ContextMenu
    $menu.Resources = New-MenuResource $Button
    for ($n = 0; $n -lt $Items.Count; $n += 2) {
        $mi = New-Object Windows.Controls.MenuItem; $mi.Header = $Items[$n]; $mi.Tag = $Items[$n + 1]
        $mi.Add_Click({ $a = $this.Tag; Invoke-Safely { & $a } })
        [void]$menu.Items.Add($mi)
    }
    $menu.PlacementTarget = $Button; $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
}
#endregion SCREEN


# ---------------------------------------------------------------------------
#  Start
# ---------------------------------------------------------------------------
$script:StartLook = $script:Settings.Look
$script:Tab = 'All'
$script:Panel = 'All'
$script:Sex = ''
$script:Age = ''
$script:RowCache = @{}
if (@('Name', 'Class', 'Age', 'Fare') -notcontains $script:Settings.Sort) { $script:Settings.Sort = 'Name' }
if (@('List', 'Stats') -notcontains $script:Settings.View) { $script:Settings.View = 'List' }
try {
    Read-Passengers
    Read-Notes
    $window = New-XamlWindow $mainXaml
    $script:Window = $window
    $window.Title = "$script:AppName v$script:AppVersion"   # name and version, so the title bar always shows which build is running
    $area = [Windows.SystemParameters]::WorkArea
    $window.Width  = [Math]::Min($area.Width, [Math]::Max(1300, $area.Width * 0.72))
    $window.Height = [Math]::Min($area.Height, [Math]::Max(820, $area.Height * 0.82))
    $saved = @("$($script:Settings.Window)" -split ',' | Where-Object { $_ -ne '' })
    if ($saved.Count -ge 4) {
        $l = [double]$saved[0]; $tp = [double]$saved[1]; $wd = [double]$saved[2]; $ht = [double]$saved[3]
        $vs = [Windows.SystemParameters]::VirtualScreenWidth; $vh = [Windows.SystemParameters]::VirtualScreenHeight
        $vl = [Windows.SystemParameters]::VirtualScreenLeft; $vt = [Windows.SystemParameters]::VirtualScreenTop
        if ($wd -ge 900 -and $ht -ge 500 -and $l -ge $vl - 50 -and $tp -ge $vt - 50 -and $l + 200 -le $vl + $vs -and $tp + 100 -le $vt + $vh) {
            $window.WindowStartupLocation = 'Manual'; $window.Left = $l; $window.Top = $tp; $window.Width = $wd; $window.Height = $ht
            if ($saved.Count -ge 5 -and $saved[4] -eq '1') { $window.WindowState = 'Maximized' }
        }
    }
    $zoom = [Math]::Max(1.0, [Math]::Min(1.3, $area.Width / 1900.0))
    if ($zoom -gt 1.01) { $window.FindName('Root').LayoutTransform = New-Object Windows.Media.ScaleTransform $zoom, $zoom }
    if ($script:AppIcon) { $window.Icon = $script:AppIcon }
    $ui = @{}
    foreach ($n in 'ImgLogo', 'TxtSummary', 'BtnExport', 'BtnBackup', 'BtnView', 'BtnViewIcon', 'BtnViewText', 'BtnSettings', 'BtnHelp', 'BtnAbout', 'TxtStatus', 'PhotoProgress', 'TxtPhotoLoad', 'PhotoBar', 'PhotoBarBox',
                   'LstPanel', 'LstTabs', 'TxtFind', 'TxtFindHint', 'BtnClearFind', 'TxtSurname', 'TxtSurnameHint', 'BtnClearSurname', 'BtnClearAll',
                   'CmbSex', 'CmbAge', 'CmbSort', 'EmptyPanel', 'TxtEmpty', 'LstPeople', 'StatsPanel', 'StatsHost', 'TxtPick', 'DetailPanel',
                   'DtHead', 'DtTitle', 'DtWho', 'DtFateBox', 'DtFate', 'DtFacts', 'DtTicketBox', 'DtTicketHead', 'DtTicket', 'DtStar', 'DtNotes', 'DtPicBox', 'DtPicture', 'BtnPicture', 'BtnNoPicture', 'DtCredit', 'DtCreditLink', 'DtCreditText', 'LstOnly', 'DtWiki', 'DtWikiLink') { $ui[$n] = $window.FindName($n) }
    $ui.DtCreditLink.Add_RequestNavigate({ param($s, $e) if ($e.Uri) { Start-Process $e.Uri.AbsoluteUri }; $e.Handled = $true })
    $ui.DtWikiLink.Add_RequestNavigate({ param($s, $e) if ($e.Uri) { Start-Process $e.Uri.AbsoluteUri }; $e.Handled = $true })
    $ui.LstOnly.AddHandler([Windows.Controls.Primitives.ToggleButton]::ClickEvent, [Windows.RoutedEventHandler]{
        param($s, $e)
        $cb = $e.OriginalSource
        if (-not ($cb -is [Windows.Controls.CheckBox])) { return }
        $script:Only[[string]$cb.Tag] = [bool]$cb.IsChecked
        Invoke-Safely { Save-PersonNotes; Show-People -Keep }
    })
    $script:PhotoTimer = New-Object Windows.Threading.DispatcherTimer
    $script:PhotoTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:PhotoTimer.Add_Tick({ Invoke-Safely { Complete-PhotoLookup } })
    $script:UI = $ui
    $ui.ImgLogo.Source = Get-AssetImage 'Titanic-Passenger-Explorer.png'

    foreach ($o in @(@{ K = ''; T = 'Women and men' }, @{ K = 'female'; T = 'Women and girls' }, @{ K = 'male'; T = 'Men and boys' })) {
        $ci = New-Object Windows.Controls.ComboBoxItem; $ci.Content = $o.T; $ci.Tag = $o.K; [void]$ui.CmbSex.Items.Add($ci)
    }
    $ui.CmbSex.SelectedIndex = 0
    $ci = New-Object Windows.Controls.ComboBoxItem; $ci.Content = 'Any age'; $ci.Tag = ''; [void]$ui.CmbAge.Items.Add($ci)
    foreach ($b in $script:AgeBands) { $ci = New-Object Windows.Controls.ComboBoxItem; $ci.Content = $b; $ci.Tag = $b; [void]$ui.CmbAge.Items.Add($ci) }
    $ui.CmbAge.SelectedIndex = 0
    foreach ($o in @(@{ K = 'Name'; T = 'Surname A to Z' }, @{ K = 'Class'; T = 'Class' }, @{ K = 'Age'; T = 'Age, youngest first' }, @{ K = 'Fare'; T = 'Fare, dearest first' })) {
        $ci = New-Object Windows.Controls.ComboBoxItem; $ci.Content = $o.T; $ci.Tag = $o.K; [void]$ui.CmbSort.Items.Add($ci)
        if ($script:Settings.Sort -eq $o.K) { $ui.CmbSort.SelectedItem = $ci }
    }
    if (-not $ui.CmbSort.SelectedItem) { $ui.CmbSort.SelectedIndex = 0 }

    # Typing in the find boxes waits a moment before the list is filled again, so it keeps up with typing.
    $script:FindTimer = New-Object Windows.Threading.DispatcherTimer
    $script:FindTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:FindTimer.Add_Tick({ $script:FindTimer.Stop(); Invoke-Safely { Save-PersonNotes; Show-People } })
    $onFind = {
        $ui.BtnClearFind.IsEnabled = [bool]$ui.TxtFind.Text; $ui.TxtFindHint.Visibility = if ($ui.TxtFind.Text) { 'Collapsed' } else { 'Visible' }
        $ui.BtnClearSurname.IsEnabled = [bool]$ui.TxtSurname.Text; $ui.TxtSurnameHint.Visibility = if ($ui.TxtSurname.Text) { 'Collapsed' } else { 'Visible' }
        if (-not $script:Clearing) { $script:FindTimer.Stop(); $script:FindTimer.Start() }
    }
    $ui.TxtFind.Add_TextChanged($onFind)
    $ui.TxtSurname.Add_TextChanged($onFind)
    $ui.BtnClearFind.Add_Click({ $ui.TxtFind.Text = ''; $ui.TxtFind.Focus() | Out-Null })
    $ui.BtnClearSurname.Add_Click({ $ui.TxtSurname.Text = ''; $ui.TxtSurname.Focus() | Out-Null })
    $ui.BtnClearAll.Add_Click({ Invoke-Safely { Save-PersonNotes; Clear-AllFilters; Set-Status 'Showing everyone.' } })
    $ui.CmbSex.Add_SelectionChanged({ if ($script:UI -and -not $script:Clearing -and $ui.CmbSex.SelectedItem) { $script:Sex = [string]$ui.CmbSex.SelectedItem.Tag; Invoke-Safely { Save-PersonNotes; Show-People -Keep } } })
    $ui.CmbAge.Add_SelectionChanged({ if ($script:UI -and -not $script:Clearing -and $ui.CmbAge.SelectedItem) { $script:Age = [string]$ui.CmbAge.SelectedItem.Tag; Invoke-Safely { Save-PersonNotes; Show-People -Keep } } })
    $ui.CmbSort.Add_SelectionChanged({ if ($script:UI -and $ui.CmbSort.SelectedItem) { $script:Settings.Sort = [string]$ui.CmbSort.SelectedItem.Tag; Invoke-Safely { Save-PersonNotes; Show-People -Keep } } })

    $ui.BtnSettings.Add_Click({ Invoke-Safely { Show-Settings } })
    $ui.BtnHelp.Add_Click({ Show-Help })
    $ui.BtnAbout.Add_Click({ Show-About -Owner $window })
    $ui.BtnView.Add_Click({ Invoke-Safely { Switch-View } })
    $ui.BtnExport.Add_Click({ Show-MenuOn $ui.BtnExport @('The people shown now (spreadsheet)...', { Export-PeopleCsv }, 'All the passengers (spreadsheet)...', { Export-PeopleCsv -Which All }, 'Only my people: starred or with notes (spreadsheet)...', { Export-PeopleCsv -Which Mine }) })
    $ui.BtnBackup.Add_Click({ Show-MenuOn $ui.BtnBackup @('Save a backup of my stars, notes and pictures (zip)...', { Save-Backup }, 'Restore a backup...', { Restore-Backup }) })
    $ui.LstTabs.Add_SelectionChanged({ if ($script:TabsLoading -or -not $ui.LstTabs.SelectedItem) { return }; $script:Tab = $ui.LstTabs.SelectedItem.Key; Invoke-Safely { Save-PersonNotes; Show-People -Keep } })
    $ui.LstPanel.Add_SelectionChanged({ if ($script:PanelLoading -or -not $ui.LstPanel.SelectedItem) { return }; $script:Panel = $ui.LstPanel.SelectedItem.Key; Invoke-Safely { Save-PersonNotes; Show-People } })
    $ui.LstPeople.Add_SelectionChanged({ if (-not $script:Loading) { Invoke-Safely { Save-PersonNotes; Show-Detail } } })
    $ui.LstPeople.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
            param($s, $e)
            $cb = $e.OriginalSource
            if ($cb -is [Windows.Controls.CheckBox] -and $cb.Name -eq 'StarTick' -and $cb.DataContext) {
                $e.Handled = $true
                $row = $cb.DataContext
                Invoke-Safely { Set-Star $row.Person ([bool]$cb.IsChecked) }
            }
        })
    $ui.LstPeople.Add_KeyDown({
            param($s, $e)
            if ($e.Key -eq 'Space' -and $ui.LstPeople.SelectedItem) { $e.Handled = $true; $r = $ui.LstPeople.SelectedItem; Invoke-Safely { Set-Star $r.Person (-not $r.Star) } }
        })
    $ui.DtTicket.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
            param($s, $e)
            $b = $e.OriginalSource
            if ($b -is [Windows.Controls.Button] -and $b.Tag) { $id = [string]$b.Tag; Invoke-Safely { Select-Person $id } }
        })
    $ui.BtnPicture.Add_Click({ Invoke-Safely { Add-Picture } })
    $ui.DtPicBox.Add_MouseLeftButtonUp({ Invoke-Safely { Add-Picture } })
    $ui.BtnNoPicture.Add_Click({ $p = Get-SelectedPerson; if ($p) { Invoke-Safely { Set-Picture $p '' } } })
    $ui.DtStar.Add_Click({ $p = Get-SelectedPerson; if ($p -and -not $script:DetailLoading) { Invoke-Safely { Set-Star $p ([bool]$ui.DtStar.IsChecked) } } })
    $script:NotesTimer = New-Object Windows.Threading.DispatcherTimer
    $script:NotesTimer.Interval = [TimeSpan]::FromMilliseconds(800)
    $script:NotesTimer.Add_Tick({ Invoke-Safely { Save-PersonNotes } })
    $ui.DtNotes.Add_TextChanged({ if (-not $script:DetailLoading) { $script:NotesTimer.Stop(); $script:NotesTimer.Start() } })
    $ui.DtNotes.Add_LostKeyboardFocus({ Invoke-Safely { Save-PersonNotes } })
    $window.Add_PreviewKeyDown({
            param($s, $e)
            $ctrl = [Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control
            if ($ctrl -and $e.Key -eq 'F') { $e.Handled = $true; $ui.TxtFind.Focus() | Out-Null; $ui.TxtFind.SelectAll() }
            elseif ($ctrl -and $e.Key -eq 'T') { $e.Handled = $true; Invoke-Safely { Switch-View } }
            elseif ($e.Key -eq 'F1') { $e.Handled = $true; Show-Help }
        })

    $window.Add_ContentRendered({
            Invoke-Safely {
                Initialize-Panel
                Read-PhotoBad
                Show-People
                [void](Start-PhotoPrefetch)
                if ($env:TPE_TEST_HOOK) { . $env:TPE_TEST_HOOK }
            }
        })
    $window.Add_Closing({
            Invoke-Safely { Save-PersonNotes }
            $b = $window.RestoreBounds
            if ($b.Width -gt 0 -and $b.Height -gt 0) {
                $script:Settings.Window = '{0},{1},{2},{3},{4}' -f [int]$b.Left, [int]$b.Top, [int]$b.Width, [int]$b.Height, $(if ($window.WindowState -eq 'Maximized') { 1 } else { 0 })
            }
            Save-AppSetting
        })
    Write-AppLog "Started v$script:AppVersion from $script:ProgramDir"
    [void]$window.ShowDialog()
} catch {
    $inner = $_.Exception.InnerException
    $where = if ($inner -and $inner.ErrorRecord) { $inner.ErrorRecord.InvocationInfo.PositionMessage + ' ' + $inner.ErrorRecord.ScriptStackTrace } else { $_.InvocationInfo.PositionMessage }
    Write-AppLog "Error: $($_.Exception.Message) $where"
    [void][Windows.MessageBox]::Show("$script:AppName couldn't start:`n`n$($_.Exception.Message)`n`nDetails are in $script:LogPath", $script:AppName, 'OK', 'Error')
    exit 1
}
