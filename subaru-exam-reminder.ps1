param(
    [switch]$Diagnose
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

Add-Type -Namespace FishReminder -Name Native -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint flags);'

# ===== 1. 考试数据（物理实验下 / 中国近现代史纲要 / 大学物理上 已删） =====
$script:WeekNames = @('周日', '周一', '周二', '周三', '周四', '周五', '周六')
$script:Invariant = [System.Globalization.CultureInfo]::InvariantCulture

$script:ExamRows = @(
    @{ Name = '离散数学';           Date = '2026-12-30'; Begin = '13:30'; End = '15:20'; Room = '教3-202' },
    @{ Name = 'Java软件开发';       Date = '2027-01-05'; Begin = '10:25'; End = '12:15'; Room = '教3-202' },
    @{ Name = '信息安全数学基础';   Date = '2027-01-05'; Begin = '18:30'; End = '20:20'; Room = '教3-101' },
    @{ Name = '写作与沟通';         Date = '2027-01-06'; Begin = '13:30'; End = '15:20'; Room = '教2-209' },
    @{ Name = '大学物理（下）';     Date = '2027-01-06'; Begin = '18:30'; End = '20:20'; Room = '教3-304' },
    @{ Name = '马克思主义基本原理'; Date = '2027-01-07'; Begin = '08:00'; End = '09:50'; Room = '教2-512' },
    @{ Name = '数据结构';           Date = '2027-01-07'; Begin = '18:30'; End = '20:20'; Room = '教2-301' },
    @{ Name = '概率论与数理统计';   Date = '2027-01-08'; Begin = '10:25'; End = '12:15'; Room = '教2-302' },
    @{ Name = '大学英语 IV';        Date = '2027-01-13'; Begin = '13:30'; End = '15:30'; Room = '教3-301' }
)

$script:Exams = @(
    foreach ($r in $script:ExamRows) {
        [pscustomobject]@{
            Name  = $r.Name
            Room  = $r.Room
            Start = [datetime]::ParseExact(('{0} {1}' -f $r.Date, $r.Begin), 'yyyy-MM-dd HH:mm', $script:Invariant)
            End   = [datetime]::ParseExact(('{0} {1}' -f $r.Date, $r.End),   'yyyy-MM-dd HH:mm', $script:Invariant)
        }
    }
)
$script:Exams = @($script:Exams | Sort-Object Start)

# ===== 2. 纯逻辑：卡片上要显示的东西 =====
function Format-DayLabel {
    param([datetime]$Day)
    '{0} {1}月{2}日' -f $script:WeekNames[[int]$Day.DayOfWeek], $Day.Month, $Day.Day
}

function Format-Clock {
    param([timespan]$Span)
    if ($Span.TotalSeconds -lt 0) { $Span = [timespan]::Zero }
    if ($Span.TotalHours -ge 1) {
        return ('{0:00}:{1:00}:{2:00}' -f [int][math]::Floor($Span.TotalHours), $Span.Minutes, $Span.Seconds)
    }
    return ('{0:00}:{1:00}' -f $Span.Minutes, $Span.Seconds)
}

function Format-Until {
    param([timespan]$Span)
    if ($Span.TotalSeconds -lt 0) { $Span = [timespan]::Zero }
    if ($Span.Days -ge 1) {
        return ('{0}天{1}时{2:00}分 后开考' -f $Span.Days, $Span.Hours, $Span.Minutes)
    }
    if ($Span.TotalHours -ge 1) {
        return ('{0}时{1:00}分 后开考' -f $Span.Hours, $Span.Minutes)
    }
    return ('{0:00}:{1:00} 后开考' -f $Span.Minutes, $Span.Seconds)
}

function Get-AllRows {
    param([datetime]$Now)
    $rows = @()
    $lastDay = [datetime]::MinValue
    $nextMarked = $false
    foreach ($e in $script:Exams) {
        $isPast = $e.End -le $Now
        $isNow  = (-not $isPast) -and ($e.Start -le $Now)
        $isNext = (-not $isPast) -and (-not $isNow) -and (-not $nextMarked)
        if ($isNext) { $nextMarked = $true }

        if ($e.Start.Date -ne $lastDay) {
            $lastDay = $e.Start.Date
            $rows += @{
                Kind = 'group'; Name = (Format-DayLabel $lastDay)
                Time = ''; State = ''
                Highlight = $false; Dim = $false; Room = ''
            }
        }

        $state = ''
        if ($isPast) { $state = '已结束' }
        elseif ($isNow) { $state = '进行中…' }
        elseif ($isNext) { $state = '下一场' }

        $rows += @{
            Kind = 'exam'
            Name = $e.Name
            Time = ('{0}-{1}' -f $e.Start.ToString('HH:mm'), $e.End.ToString('HH:mm'))
            State     = $state
            Highlight = $isNow
            Dim       = $isPast
            Room      = $e.Room
        }
    }
    return ,$rows
}

function Get-ViewState {
    param([datetime]$Now)
    if (-not $Now) { $Now = Get-Date }
    $exams = $script:Exams
    $today = $Now.Date

    $current = $null
    foreach ($e in $exams) {
        if ($e.Start -le $Now -and $e.End -gt $Now) { $current = $e; break }
    }

    $rows = Get-AllRows -Now $Now

    if ($current) {
        return @{
            Style     = 'now'
            DateLine  = Format-DayLabel $today
            Countdown = '距交卷 ' + (Format-Clock ($current.End - $Now))
            Rows      = $rows
            FootNote  = ''
        }
    }

    $next = @($exams | Where-Object { $_.Start -gt $Now }) | Select-Object -First 1
    if (-not $next) {
        return @{
            Style     = 'done'
            DateLine  = Format-DayLabel $today
            Countdown = '共 9 门已清空'
            Rows      = $rows
            FootNote  = '本鱼已经游回池塘，祝主人假期愉快'
        }
    }

    $left = $next.Start - $Now
    $foot = ''
    if ($next.Start.Date -ne $today) { $foot = '今天无考试' }
    return @{
        Style     = if ($left.TotalMinutes -le 90) { 'soon' } else { 'normal' }
        DateLine  = Format-DayLabel $today
        Countdown = Format-Until $left
        Rows      = $rows
        FootNote  = $foot
    }
}

if ($Diagnose) {
    $probe = @(
        (Get-Date),
        ([datetime]'2026-12-30 12:00'),
        ([datetime]'2026-12-30 14:00'),
        ([datetime]'2027-01-05 09:50'),
        ([datetime]'2027-01-06 08:30'),
        ([datetime]'2027-01-08 12:30'),
        ([datetime]'2027-01-13 15:31')
    )
    foreach ($t in $probe) {
        $v = Get-ViewState -Now $t
        $rows = ($v.Rows | ForEach-Object { if ($_.Kind -eq 'group') { '[' + $_.Name + ']' } else { '{0} {1} {2} {3}' -f $_.Name, $_.Time, $_.Room, $_.State } }) -join ' / '
        '[{0}] {1} | {2} | {3} | {4} | {5}' -f $t.ToString('yyyy-MM-dd HH:mm'), $v.Style, $v.DateLine, $v.Countdown, $rows, $v.FootNote
    }
    return
}

# ===== 3. 单实例 =====
$created = $false
$script:Mutex = New-Object System.Threading.Mutex($true, 'FishExamReminder_B250417', [ref]$created)
if (-not $created) { return }

# ===== 4. 载入界面 =====
$script:Dir = $PSScriptRoot
$script:ConfigPath = Join-Path $script:Dir 'config.json'
$xamlText = Get-Content -LiteralPath (Join-Path $script:Dir 'ui.xaml') -Raw -Encoding UTF8
$reader = New-Object System.Xml.XmlNodeReader ([xml]$xamlText)
$script:Win = [System.Windows.Markup.XamlReader]::Load($reader)

$script:ElCard      = $script:Win.FindName('Card')
$script:ElDate      = $script:Win.FindName('DateLine')
$script:ElCountdown = $script:Win.FindName('Countdown')
$script:ElRows      = $script:Win.FindName('RowsHost')
$script:ElFoot      = $script:Win.FindName('FootNote')
$script:ElFish      = $script:Win.FindName('Avatar')
$script:ElBtnClose  = $script:Win.FindName('BtnClose')
$script:ElBtnReload = $script:Win.FindName('BtnReload')
$script:ElBtnMin    = $script:Win.FindName('BtnMin')
$script:ElMini      = $script:Win.FindName('Mini')
$script:MiTop       = $script:Win.FindName('MiTop')
$script:MiFish      = $script:Win.FindName('MiFish')
$script:MiBg        = $script:Win.FindName('MiBg')
$script:ElBackdrop  = $script:Win.FindName('Backdrop')
$script:ElScrim     = $script:Win.FindName('Scrim')
$script:MiReload    = $script:Win.FindName('MiReload')
$script:MiReset     = $script:Win.FindName('MiReset')
$script:MiAutostart = $script:Win.FindName('MiAutostart')
$script:MiExit      = $script:Win.FindName('MiExit')

$conv = New-Object System.Windows.Media.BrushConverter
$script:BrushCache = @{}
function New-Colour {
    param([string]$Hex)
    if (-not $script:BrushCache.ContainsKey($Hex)) {
        $script:BrushCache[$Hex] = $conv.ConvertFromString($Hex)
    }
    return $script:BrushCache[$Hex]
}

$script:CardTheme = @{
    normal = @{ Accent = (New-Colour '#B7A6FF'); Border = (New-Colour '#597A6CF5') }
    soon   = @{ Accent = (New-Colour '#E3B6FF'); Border = (New-Colour '#80B47CFF') }
    now    = @{ Accent = (New-Colour '#8AD7FF'); Border = (New-Colour '#668AD7FF') }
    done   = @{ Accent = (New-Colour '#C0B4FF'); Border = (New-Colour '#66C0B4FF') }
}

# ===== 萌版 486 头像 =====
$script:AvatarPath = Join-Path $script:Dir 'avatar.png'
if (Test-Path -LiteralPath $script:AvatarPath) {
    try {
        $ai = New-Object System.Windows.Media.Imaging.BitmapImage
        $ai.BeginInit()
        $ai.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $ai.UriSource = New-Object System.Uri($script:AvatarPath)
        $ai.EndInit()
        $ai.Freeze()
        $avBrush = New-Object System.Windows.Media.ImageBrush($ai)
        $avBrush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
        $avBrush.AlignmentX = [System.Windows.Media.AlignmentX]::Center
        $avBrush.AlignmentY = [System.Windows.Media.AlignmentY]::Center
        $script:ElFish.Background = $avBrush
        if ($script:ElMini) { $script:ElMini.Background = $avBrush }
    } catch { }
}

# ===== 背景图（铺在卡片底下） =====
$script:BgPath = Join-Path $script:Dir 'bg.jpg'
$script:HasBg = $false
if (Test-Path -LiteralPath $script:BgPath) {
    try {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.UriSource = New-Object System.Uri($script:BgPath)
        $bi.EndInit()
        $bi.Freeze()
        $bgBrush = New-Object System.Windows.Media.ImageBrush($bi)
        $bgBrush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
        $bgBrush.AlignmentX = [System.Windows.Media.AlignmentX]::Center
        $bgBrush.AlignmentY = [System.Windows.Media.AlignmentY]::Center
        $script:ElBackdrop.Background = $bgBrush
        $script:HasBg = $true
    } catch { }
}

function Set-Background {
    param([bool]$Show)
    if ($Show -and $script:HasBg) {
        $script:ElBackdrop.Visibility = 'Visible'
        $script:ElScrim.Visibility    = 'Visible'
        $script:ElCard.Background     = (New-Colour '#00000000')
    } else {
        $script:ElBackdrop.Visibility = 'Collapsed'
        $script:ElScrim.Visibility    = 'Collapsed'
        $script:ElCard.Background     = (New-Colour '#E81A1630')
    }
    $script:MiBg.IsChecked = [bool]($Show -and $script:HasBg)
}

$script:TextShadow = $null
function New-TextShadow {
    if ($null -ne $script:TextShadow) { return $script:TextShadow }
    $fx = New-Object System.Windows.Media.Effects.DropShadowEffect
    $fx.BlurRadius = 2
    $fx.ShadowDepth = 0
    $fx.Opacity = 0.8
    $fx.Color = [System.Windows.Media.Colors]::Black
    $script:TextShadow = $fx
    return $fx
}
function New-RowControl {
    param($Row)

    # 日期分组标题
    if ($Row.Kind -eq 'group') {
        $label = New-Object System.Windows.Controls.TextBlock
        $label.Text = $Row.Name
        $label.FontSize = 11
        $label.Foreground = New-Colour '#A69ED2'
        $label.Margin = New-Object System.Windows.Thickness 2, 7, 0, 2
        $label.Effect = New-TextShadow
        return $label
    }

    $border = New-Object System.Windows.Controls.Border
    $border.CornerRadius = New-Object System.Windows.CornerRadius 8
    $border.Padding = New-Object System.Windows.Thickness 8, 4, 8, 4
    $border.Margin = New-Object System.Windows.Thickness -6, 0, -6, 0
    if ($Row.Highlight) { $border.Background = New-Colour '#337A6CF5' }

    $grid = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition
    $c0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $c1 = New-Object System.Windows.Controls.ColumnDefinition
    $c1.Width = [System.Windows.GridLength]::Auto
    $c2 = New-Object System.Windows.Controls.ColumnDefinition
    $c2.Width = [System.Windows.GridLength]::Auto
    $c3 = New-Object System.Windows.Controls.ColumnDefinition
    $c3.Width = [System.Windows.GridLength]::Auto
    [void]$grid.ColumnDefinitions.Add($c0)
    [void]$grid.ColumnDefinitions.Add($c1)
    [void]$grid.ColumnDefinitions.Add($c2)
    [void]$grid.ColumnDefinitions.Add($c3)

    $nameColor = '#F4F0FF'
    if ($Row.Highlight) { $nameColor = '#FFFFFF' }
    if ($Row.Dim)       { $nameColor = '#6B6488' }

    $name = New-Object System.Windows.Controls.TextBlock
    $name.Text = $Row.Name
    $name.FontSize = 13
    $name.Foreground = New-Colour $nameColor
    $name.TextTrimming = 'CharacterEllipsis'
    $name.VerticalAlignment = 'Center'
    $name.Effect = New-TextShadow
    [System.Windows.Controls.Grid]::SetColumn($name, 0)
    [void]$grid.Children.Add($name)

    $timeColor = '#E3DEFF'
    if ($Row.Dim) { $timeColor = '#655E86' }
    $time = New-Object System.Windows.Controls.TextBlock
    $time.Text = $Row.Time
    $time.FontSize = 12
    $time.Foreground = New-Colour $timeColor
    $time.Margin = New-Object System.Windows.Thickness 8, 0, 0, 0
    $time.VerticalAlignment = 'Center'
    $time.Effect = New-TextShadow
    [System.Windows.Controls.Grid]::SetColumn($time, 1)
    [void]$grid.Children.Add($time)

    $roomColor = '#C9C2EE'
    if ($Row.Dim) { $roomColor = '#655E86' }
    $room = New-Object System.Windows.Controls.TextBlock
    $room.Text = $Row.Room
    $room.FontSize = 11.5
    $room.Foreground = New-Colour $roomColor
    $room.Margin = New-Object System.Windows.Thickness 8, 0, 0, 0
    $room.VerticalAlignment = 'Center'
    $room.Effect = New-TextShadow
    [System.Windows.Controls.Grid]::SetColumn($room, 2)
    [void]$grid.Children.Add($room)

    $state = New-Object System.Windows.Controls.TextBlock
    $state.Text = $Row.State
    $state.FontSize = 11
    $stateColor = '#8AD7FF'
    if ($Row.Dim) { $stateColor = '#655E86' }
    if ($Row.State -eq '下一场') { $stateColor = '#B7A6FF' }
    $state.Foreground = New-Colour $stateColor
    $state.Margin = New-Object System.Windows.Thickness 8, 0, 0, 0
    $state.VerticalAlignment = 'Center'
    $state.Effect = New-TextShadow
    if ([string]::IsNullOrEmpty($Row.State)) { $state.Visibility = 'Collapsed' }
    [System.Windows.Controls.Grid]::SetColumn($state, 3)
    [void]$grid.Children.Add($state)

    $border.Child = $grid
    return $border
}

$script:LastSig = ''

function Update-View {
    $now = Get-Date
    $v = Get-ViewState -Now $now
    $t = $script:CardTheme[$v.Style]

    # 每 30 秒把窗口重新压回最顶层，防止被别的置顶窗口盖住
    if ($script:Win.Topmost -and ($now - $script:LastTop).TotalSeconds -ge 30) {
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($script:Win)
        if ($helper.Handle -ne [IntPtr]::Zero) {
            [void][FishReminder.Native]::SetWindowPos($helper.Handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013)
        }
        $script:LastTop = $now
    }

    $script:ElCard.BorderBrush    = $t.Border
    $script:ElDate.Text           = $v.DateLine
    $script:ElCountdown.Text      = $v.Countdown
    $script:ElCountdown.Foreground = $t.Accent
    $script:ElFoot.Text           = $v.FootNote

    $sigParts = @($v.Style, $v.DateLine)
    foreach ($r in $v.Rows) { $sigParts += ($r.Name + '|' + $r.Time + '|' + $r.State) }
    $sig = $sigParts -join '#'

    if ($sig -ne $script:LastSig) {
        $script:ElRows.Children.Clear()
        foreach ($r in $v.Rows) {
            [void]$script:ElRows.Children.Add((New-RowControl -Row $r))
        }
        $script:LastSig = $sig
    }

    # 最小化/还原时窗口宽度以 MiniMode 为准；换尺寸前后用右下角做锚点，避免小圆点贴到左边
    $wantW = if ($script:MiniMode) { 66 } else { 380 }
    if ($script:Placed -and [math]::Abs($script:Win.Width - $wantW) -gt 0.5) {
        $script:AnchorRight  = $script:Win.Left + $script:Win.ActualWidth
        $script:AnchorBottom = $script:Win.Top  + $script:Win.ActualHeight
        $script:HasAnchor    = $true
        $script:Win.Width = $wantW
        $script:Win.UpdateLayout()
    }
    if ($script:HasAnchor -and $script:Placed) {
        $newLeft = $script:AnchorRight  - $script:Win.ActualWidth
        $newTop  = $script:AnchorBottom - $script:Win.ActualHeight
        if ([math]::Abs($script:Win.Left - $newLeft) -gt 0.5) { $script:Win.Left = $newLeft }
        if ([math]::Abs($script:Win.Top  - $newTop)  -gt 0.5) { $script:Win.Top  = $newTop }
        if ([math]::Abs($script:Win.Width - $wantW) -le 0.5) { $script:HasAnchor = $false }
        $script:LastH = $script:Win.ActualHeight
    }

    # 第一次量到真实高度后再落位到右下角
    if (-not $script:Placed -and $script:Win.ActualHeight -gt 60) {
        Set-BottomRight
        $script:Placed = $true
        if ($script:MiniRequested) { Set-MiniMode $true }
    }
}

# ===== 5. 位置记忆 =====
$script:HavePos = $false
$script:MiniRequested = $false
if (Test-Path -LiteralPath $script:ConfigPath) {
    try {
        $cfg = Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $cfg.left -and $null -ne $cfg.top) {
            $script:Win.Left = [double]$cfg.left
            $script:Win.Top  = [double]$cfg.top
            $script:HavePos  = $true
        }
        if ($null -ne $cfg.topmost) {
            $script:Win.Topmost = [bool]$cfg.topmost
            $script:MiTop.IsChecked = [bool]$cfg.topmost
        }
        if ($null -ne $cfg.showfish) {
            $show = [bool]$cfg.showfish
            $script:MiFish.IsChecked = $show
            if (-not $show) { $script:ElFish.Visibility = 'Collapsed' }
        }
        if ($null -ne $cfg.bgimage) {
            Set-Background ([bool]$cfg.bgimage)
            $script:BgSetByCfg = $true
        }
        if ($null -ne $cfg.mini -and [bool]$cfg.mini) {
            $script:MiniRequested = $true
        }
    } catch { }
}

$script:Placed = $script:HavePos
$script:LastH  = 0.0

Add-Type -AssemblyName System.Windows.Forms

# 默认落点：副屏右下角（没有副屏就退到主屏），并换算成 WPF 的 DIP
function Get-TargetWorkAreaDip {
    try {
        $sysW = [System.Windows.SystemParameters]::PrimaryScreenWidth
        $primW = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width
        $k = 1.0
        if ($primW -gt 0 -and $sysW -gt 0) { $k = $sysW / $primW }

        $all = [System.Windows.Forms.Screen]::AllScreens
        $target = $all | Where-Object { -not $_.Primary } | Select-Object -First 1
        if (-not $target) { $target = [System.Windows.Forms.Screen]::PrimaryScreen }
        $wa = $target.WorkingArea
        return @{
            Left   = $wa.Left * $k
            Top    = $wa.Top * $k
            Right  = $wa.Right * $k
            Bottom = $wa.Bottom * $k
            Screen = $target.DeviceName
            IsSecondary = [bool](-not $target.Primary)
        }
    } catch { }
    $a = [System.Windows.SystemParameters]::WorkArea
    return @{ Left = $a.Left; Top = $a.Top; Right = $a.Right; Bottom = $a.Bottom; IsSecondary = $false }
}

function Set-BottomRight {
    $area = Get-TargetWorkAreaDip
    $script:Win.Left = $area.Right  - $script:Win.ActualWidth  - 18
    $script:Win.Top  = $area.Bottom - $script:Win.ActualHeight - 18
    $script:LastH = $script:Win.ActualHeight
}

# 最小化：只留一颗头像圆点，点一下还原
$script:MiniMode = $false
$script:HasAnchor = $false
function Set-MiniMode {
    param([bool]$Mini)
    $script:MiniMode = $Mini
    if ($Mini) {
        $script:ElCard.Visibility = 'Collapsed'
        $script:ElMini.Visibility = 'Visible'
    } else {
        $script:ElMini.Visibility = 'Collapsed'
        $script:ElCard.Visibility = 'Visible'
    }
}

# 卡片行数会变，窗口高度跟着变时贴住底边
$script:Win.Add_SizeChanged({
    $h = $script:Win.ActualHeight
    if ($script:LastH -gt 0 -and [math]::Abs($script:LastH - $h) -gt 0.5) {
        $script:Win.Top = $script:Win.Top + ($script:LastH - $h)
    }
    $script:LastH = $h
})

$script:Win.Add_Loaded({ Update-View })

$script:Win.Add_MouseLeftButtonDown({
    try { $script:Win.DragMove() } catch { }
})

$script:Win.Add_Closing({
    try {
        $cfg = @{
            left     = $script:Win.Left
            top      = $script:Win.Top
            topmost  = [bool]$script:Win.Topmost
            showfish = [bool]$script:MiFish.IsChecked
            bgimage  = [bool]$script:MiBg.IsChecked
            mini     = [bool]$script:MiniMode
        }
        ($cfg | ConvertTo-Json -Compress) | Set-Content -LiteralPath $script:ConfigPath -Encoding UTF8
    } catch { }
})

# ===== 6. 按钮与右键菜单 =====
$script:ElBtnClose.Add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    $script:Timer.Stop()
    $script:Win.Close()
})
$script:ElBtnReload.Add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Update-View
})
$script:ElBtnMin.Add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Set-MiniMode $true
})
$script:ElMini.Add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Set-MiniMode $false
})

$script:MiTop.Add_Click({ $script:Win.Topmost = [bool]$script:MiTop.IsChecked })

$script:MiFish.Add_Click({
    if ($script:MiFish.IsChecked) { $script:ElFish.Visibility = 'Visible' }
    else { $script:ElFish.Visibility = 'Collapsed' }
})

$script:MiBg.Add_Click({
    Set-Background ([bool]$script:MiBg.IsChecked)
})

$script:MiReload.Add_Click({ Update-View })

$script:MiReset.Add_Click({ Set-BottomRight })
$script:MiReset.Header = if ((Get-TargetWorkAreaDip).IsSecondary) { '挪到副屏右下角' } else { '挪回右下角' }

$script:MiMin = $script:Win.FindName('MiMin')
$script:MiMin.Add_Click({ Set-MiniMode $true })

$script:StartupDir  = [Environment]::GetFolderPath('Startup')
$script:StartupLink = Join-Path $script:StartupDir 'FishExamReminder.lnk'
$script:MiAutostart.IsChecked = Test-Path -LiteralPath $script:StartupLink

$script:MiAutostart.Add_Click({
    try {
        if ($script:MiAutostart.IsChecked) {
            $sh = New-Object -ComObject WScript.Shell
            $lnk = $sh.CreateShortcut($script:StartupLink)
            $lnk.TargetPath       = Join-Path $env:SystemRoot 'System32\wscript.exe'
            $lnk.Arguments        = '"' + (Join-Path $script:Dir 'Start-SubaruReminder.vbs') + '"'
            $lnk.WorkingDirectory = $script:Dir
            $lnk.Description      = 'Subaru 486 Exam Calendar'
            $lnk.Save()
        } else {
            if (Test-Path -LiteralPath $script:StartupLink) { Remove-Item -LiteralPath $script:StartupLink -Force }
        }
    } catch { }
})

$script:MiExit.Add_Click({
    $script:Timer.Stop()
    $script:Win.Close()
})

# ===== 7. 每秒刷新 =====
$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [timespan]::FromSeconds(1)
$script:Timer.Add_Tick({ Update-View })

if (-not $script:Placed) {
    $a = Get-TargetWorkAreaDip
    $script:Win.Left = $a.Right  - $script:Win.Width - 18
    $script:Win.Top  = $a.Bottom - 240 - 18
}

$script:LastTop = Get-Date
if (-not $script:BgSetByCfg) { Set-Background $true }
Update-View
$script:Timer.Start()
[void]$script:Win.ShowDialog()
