param(
  [string]$Only = "frame,banner,rail,maids",
  [string]$Bg = "tint,silk",
  [double]$BgOpacity = 0.32,
  [switch]$Stop,
  [string]$LogPath = (Join-Path $env:TEMP "qoder-maid-atelier-overlay.log")
)
$ErrorActionPreference = "Stop"
$script:MyPid = $PID
$script:PidFile = Join-Path $env:TEMP "qoder-maid-atelier-overlay.pid"
$script:LogPath = $LogPath

function Write-Log([string]$msg) {
  try { Add-Content -LiteralPath $script:LogPath -Value ("{0:HH:mm:ss.fff} {1}" -f (Get-Date), $msg) -Encoding UTF8 } catch { }
}

if ($Stop) {
  try {
    if (Test-Path -LiteralPath $script:PidFile) {
      $oldPid = (Get-Content -LiteralPath $script:PidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
      if ($oldPid -match '^\d+$') {
        $p = Get-Process -Id ([int]$oldPid) -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -match 'powershell') { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
      }
      Remove-Item -LiteralPath $script:PidFile -Force -ErrorAction SilentlyContinue
    }
  } catch { }
  exit 0
}

try {
  if (Test-Path -LiteralPath $script:PidFile) {
    $oldPid = (Get-Content -LiteralPath $script:PidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
    if ($oldPid -match '^\d+$' -and (Get-Process -Id ([int]$oldPid) -ErrorAction SilentlyContinue)) {
      Write-Log "another instance is running; exit"
      exit 0
    }
  }
} catch { }
Set-Content -LiteralPath $script:PidFile -Value $script:MyPid -Encoding ASCII
try { Set-Content -LiteralPath $script:LogPath -Value ("--- start " + (Get-Date).ToString("s")) -Encoding UTF8 } catch { }

Add-Type @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
public static class MaidNative {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out RECT r, int size);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr insertAfter, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr hWnd, int idx);
  [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr hWnd, int idx, IntPtr val);
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  public static bool GetFrameRect(IntPtr h, out RECT r) {
    if (DwmGetWindowAttribute(h, 9, out r, Marshal.SizeOf(typeof(RECT))) == 0 && r.Right > r.Left && r.Bottom > r.Top) return true;
    return GetWindowRect(h, out r);
  }
  public static IntPtr FindQoderWindow() {
    IntPtr best = IntPtr.Zero; long bestArea = 0;
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h)) return true;
      uint pid; GetWindowThreadProcessId(h, out pid);
      if (pid == 0) return true;
      string name;
      try { name = Process.GetProcessById((int)pid).ProcessName; } catch { return true; }
      if (!name.StartsWith("Qoder", StringComparison.OrdinalIgnoreCase)) return true;
      var cn = new StringBuilder(128); GetClassName(h, cn, 128);
      if (!cn.ToString().StartsWith("Chrome_WidgetWin")) return true;
      RECT r; if (!GetWindowRect(h, out r)) return true;
      long area = (long)(r.Right - r.Left) * (long)(r.Bottom - r.Top);
      if (area > bestArea) { bestArea = area; best = h; }
      return true;
    }, IntPtr.Zero);
    return best;
  }
  public static Action OnButtonClick;
  public static IntPtr ButtonHook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled) {
    // WM_MOUSEACTIVATE -> MA_NOACTIVATE: clicking the switch button must not take foreground from Qoder.
    // WPF skips its own mouse events for the inactive window, so the click is decoded here.
    if (msg == 0x0021) { handled = true; return new IntPtr(3); }
    if (msg == 0x0201 || msg == 0x0202) {
      handled = true;
      if (msg == 0x0202) { try { Action a = OnButtonClick; if (a != null) a(); } catch { } }
      return IntPtr.Zero;
    }
    return IntPtr.Zero;
  }
}
'@
try { [void][MaidNative]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch { }

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

$script:QoderHwnd = [IntPtr]::Zero
$script:OverlayHwnd = [IntPtr]::Zero
$script:BtnHwnd = [IntPtr]::Zero
$script:LastKey = ""
$script:NoQoderTicks = 0
$script:Exiting = $false
$script:LayoutLogged = 0
$script:TrackTimer = $null

$xamlPath = Join-Path $PSScriptRoot "maid-overlay.xaml"
$assetsDir = Join-Path $PSScriptRoot "assets"
$readerSettings = New-Object System.Xml.XmlReaderSettings
$readerSettings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
$reader = [System.Xml.XmlReader]::Create($xamlPath, $readerSettings)
try { $win = [System.Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Close() }

function El([string]$name) { return $win.FindName($name) }
$frameGold = El "FrameGold"
$banner = El "Banner"
$railBadge = El "RailBadge"
$maids = El "Maids"
$imgQwen = El "ImgQwen"
$imgQwenLolita = El "ImgQwenLolita"
$imgQwenYukata = El "ImgQwenYukata"
$imgQwenMaid = El "ImgQwenMaid"
$railFace = El "RailFace"
$bgTint = El "BgTint"
$bgTintRect = El "BgTintRect"
$bgGlow1 = El "BgGlow1"
$bgGlow2 = El "BgGlow2"
$bgGlow3 = El "BgGlow3"
$bgPaper = El "BgPaper"
$bgPattern = El "BgPattern"
$bgCornerTL = El "BgCornerTL"
$bgCornerTR = El "BgCornerTR"
$bgCornerBR = El "BgCornerBR"
$bgCornerBL = El "BgCornerBL"

function Load-Bitmap([string]$p) {
  $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
  $bmp.BeginInit()
  $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
  $bmp.UriSource = New-Object System.Uri($p)
  $bmp.EndInit()
  $bmp.Freeze()
  return $bmp
}
$bmpQwen = Load-Bitmap (Join-Path $assetsDir "qwen-princess.png")
$imgQwen.Source = $bmpQwen
$imgQwenLolita.Source = Load-Bitmap (Join-Path $assetsDir "qwen-princess-lolita.png")
$imgQwenYukata.Source = Load-Bitmap (Join-Path $assetsDir "qwen-princess-yukata.png")
$imgQwenMaid.Source = Load-Bitmap (Join-Path $assetsDir "qwen-princess-maid.png")
$railBrush = New-Object System.Windows.Media.ImageBrush -ArgumentList $bmpQwen
$railBrush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
$railBrush.ViewboxUnits = [System.Windows.Media.BrushMappingMode]::RelativeToBoundingBox
$railBrush.Viewbox = New-Object System.Windows.Rect -ArgumentList 0.4155, 0.0508, 0.2578, 0.1342
$railBrush.Freeze()
$railFace.Fill = $railBrush

$bgSet = @($Bg.ToLowerInvariant().Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
function Set-BgVisible($el, [string]$name) {
  $show = ($bgSet -contains "all") -or ($bgSet -contains $name)
  $el.Visibility = if ($show) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
}
Set-BgVisible $bgTint "tint"
Set-BgVisible $bgPaper "paper"
Set-BgVisible $bgPattern "pattern"
Set-BgVisible $bgCornerTL "silk"
Set-BgVisible $bgCornerTR "silk"
Set-BgVisible $bgCornerBR "silk"
Set-BgVisible $bgCornerBL "silk"
$paperPath = Join-Path $assetsDir "bg-paper.png"
if (Test-Path -LiteralPath $paperPath) {
  $bgPaper.Fill = New-Object System.Windows.Media.ImageBrush -ArgumentList (Load-Bitmap $paperPath)
  $bgPaper.Opacity = $BgOpacity
}
$patternPath = Join-Path $assetsDir "bg-pattern.png"
if (Test-Path -LiteralPath $patternPath) {
  $pb = New-Object System.Windows.Media.ImageBrush -ArgumentList (Load-Bitmap $patternPath)
  $pb.TileMode = [System.Windows.Media.TileMode]::Tile
  $pb.ViewportUnits = [System.Windows.Media.BrushMappingMode]::Absolute
  $pb.Viewport = New-Object System.Windows.Rect -ArgumentList 0, 0, 72, 72
  $pb.Stretch = [System.Windows.Media.Stretch]::Uniform
  $pb.Freeze()
  $bgPattern.Fill = $pb
}

$script:OutfitEls = @($imgQwen, $imgQwenLolita, $imgQwenYukata, $imgQwenMaid)
$script:OutfitIndex = 0
function Show-Outfit([int]$idx) {
  $script:OutfitIndex = $idx
  for ($i = 0; $i -lt $script:OutfitEls.Count; $i++) {
    $script:OutfitEls[$i].Visibility = if ($i -eq $idx) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
  }
}
Show-Outfit 0

# The main overlay is click-through, so the outfit switch button lives in its own tiny window on top.
$btnWin = New-Object System.Windows.Window
$btnWin.WindowStyle = [System.Windows.WindowStyle]::None
$btnWin.AllowsTransparency = $true
$btnWin.Background = [System.Windows.Media.Brushes]::Transparent
$btnWin.ShowInTaskbar = $false
$btnWin.ShowActivated = $false
$btnWin.Topmost = $false
$btnWin.ResizeMode = [System.Windows.ResizeMode]::NoResize
$btnWin.WindowStartupLocation = [System.Windows.WindowStartupLocation]::Manual
$btnWin.Width = 28
$btnWin.Height = 28
$btnWin.Visibility = [System.Windows.Visibility]::Hidden
$btnGrid = New-Object System.Windows.Controls.Grid
$btnGrid.Background = [System.Windows.Media.Brushes]::Transparent
$btnGrid.Cursor = [System.Windows.Input.Cursors]::Hand
$btnFill = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(0xF2, 0x0B, 0x25, 0x45))
$btnFillHover = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(0xF2, 0x16, 0x4C, 0x68))
$btnEllipse = New-Object System.Windows.Shapes.Ellipse
$btnEllipse.Fill = $btnFill
$btnEllipse.Stroke = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(0xFF, 0xF4, 0xE4, 0xBD))
$btnEllipse.StrokeThickness = 1.1
$btnText = New-Object System.Windows.Controls.TextBlock
$btnText.Text = [string][char]0x6362
$btnText.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(0xFF, 0xF6, 0xE8, 0xC6))
$btnText.FontFamily = New-Object System.Windows.Media.FontFamily "Microsoft YaHei UI"
$btnText.FontSize = 11.5
$btnText.FontWeight = [System.Windows.FontWeights]::SemiBold
$btnText.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
$btnText.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
[void]$btnGrid.Children.Add($btnEllipse)
[void]$btnGrid.Children.Add($btnText)
$btnWin.Content = $btnGrid
$btnGrid.Add_MouseEnter({ try { $btnEllipse.Fill = $btnFillHover } catch { } })
$btnGrid.Add_MouseLeave({ try { $btnEllipse.Fill = $btnFill } catch { } })

$onlySet = @($Only.ToLowerInvariant().Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
function Set-LayerVisible($el, [string]$name) {
  $show = ($onlySet.Count -eq 0) -or ($onlySet -contains "all") -or ($onlySet -contains $name)
  $el.Visibility = if ($show) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
}
Set-LayerVisible $frameGold "frame"
Set-LayerVisible $banner "banner"
Set-LayerVisible $railBadge "rail"
Set-LayerVisible $maids "maids"

function Set-CanvasRect($el, [double]$x, [double]$y, [double]$w, [double]$h) {
  [System.Windows.Controls.Canvas]::SetLeft($el, $x)
  [System.Windows.Controls.Canvas]::SetTop($el, $y)
  if (-not [double]::IsNaN($w)) { $el.Width = $w }
  if (-not [double]::IsNaN($h)) { $el.Height = $h }
}

function Clear-Topmost([IntPtr]$hwnd) {
  # Old builds called SetWindowPos(HWND_TOPMOST) on the overlay; for an owned window that also marks
  # the owner (Qoder) TOPMOST, so Qoder stays above every other app after switching away.
  # The overlay no longer does that, so strip any stale TOPMOST left on the Qoder window.
  if ($hwnd -eq [IntPtr]::Zero) { return }
  try {
    $ex = [MaidNative]::GetWindowLongPtr($hwnd, -20).ToInt64()
    if ($ex -band 0x8) {
      [void][MaidNative]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, 0x0013)
      Write-Log ("cleared stale topmost hwnd=0x{0:X}" -f $hwnd.ToInt64())
    }
  } catch { }
}

function Hide-Overlay {
  if ($win.Visibility -ne [System.Windows.Visibility]::Hidden) { $win.Visibility = [System.Windows.Visibility]::Hidden }
  if ($btnWin.Visibility -ne [System.Windows.Visibility]::Hidden) { $btnWin.Visibility = [System.Windows.Visibility]::Hidden }
}

function Close-Overlay {
  if ($script:Exiting) { return }
  $script:Exiting = $true
  try { if ($script:TrackTimer) { $script:TrackTimer.Stop() } } catch { }
  try { $btnWin.Close() } catch { }
  try { $win.Close() } catch { }
  try { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() } catch { }
}

function Update-Layout {
  if ($script:Exiting) { return }
  if ($script:QoderHwnd -eq [IntPtr]::Zero -or -not [MaidNative]::IsWindow($script:QoderHwnd)) {
    $h = [MaidNative]::FindQoderWindow()
    if ($h -ne [IntPtr]::Zero) {
      $script:QoderHwnd = $h
      try {
        $helper = [System.Windows.Interop.WindowInteropHelper]::new($win)
        $helper.Owner = $h
        Clear-Topmost $h
        try { [System.Windows.Interop.WindowInteropHelper]::new($btnWin).Owner = $h } catch { }
        Write-Log ("owner attached hwnd=0x{0:X}" -f $h.ToInt64())
      } catch { Write-Log ("owner attach failed: " + $_.Exception.Message) }
    }
  }
  if ($script:QoderHwnd -eq [IntPtr]::Zero) {
    Hide-Overlay
    $script:NoQoderTicks++
    if ($script:NoQoderTicks -gt 250) { Close-Overlay }
    return
  }
  $script:NoQoderTicks = 0
  # Qoder CN itself can leave WS_EX_TOPMOST stuck on its main window (its drag-preview child window is
  # created parented + alwaysOnTop, which marks the owner topmost too). While set, clicking any other
  # app keeps Qoder drawn on top. Strip the flag whenever it shows up.
  Clear-Topmost $script:QoderHwnd
  if ([MaidNative]::IsIconic($script:QoderHwnd) -or -not [MaidNative]::IsWindowVisible($script:QoderHwnd)) {
    Hide-Overlay
    return
  }
  # Only show while Qoder is the foreground window; when another app is active the overlay hides.
  # The switch button lives in its own window, so treat its foreground moment as Qoder too.
  $fg = [MaidNative]::GetForegroundWindow()
  if ($fg -ne $script:QoderHwnd -and $fg -ne $script:BtnHwnd) {
    Hide-Overlay
    return
  }
  $qr = [MaidNative+RECT]::new()
  if (-not [MaidNative]::GetFrameRect($script:QoderHwnd, [ref]$qr)) { return }
  $sw = [MaidNative]::GetSystemMetrics(0)
  $sh = [MaidNative]::GetSystemMetrics(1)
  $dpi = [MaidNative]::GetDpiForWindow($script:OverlayHwnd)
  if ($dpi -eq 0) { $dpi = 96 }
  $scale = [double]$dpi / 96.0
  $key = "{0},{1},{2},{3},{4},{5},{6}" -f $qr.Left, $qr.Top, $qr.Right, $qr.Bottom, $sw, $sh, $dpi
  if ($key -eq $script:LastKey -and $win.Visibility -eq [System.Windows.Visibility]::Visible) { return }
  $script:LastKey = $key
  # The overlay is an owned window of Qoder, so Windows keeps it above Qoder on its own.
  # Never make it topmost: SetWindowPos(HWND_TOPMOST) on an owned window also marks the owner (Qoder)
  # TOPMOST, which pins Qoder above all other apps ("clicking another app jumps back to Qoder").
  $qL = $qr.Left / $scale
  $qT = $qr.Top / $scale
  $qW = ($qr.Right - $qr.Left) / $scale
  $qH = ($qr.Bottom - $qr.Top) / $scale
  Set-CanvasRect $frameGold ($qL + 7.5) ($qT + 7.5) ($qW - 15) ($qH - 15)
  Set-CanvasRect $banner ($qL + ($qW - 360) / 2) ($qT + 3) ([double]::NaN) ([double]::NaN)
  Set-CanvasRect $railBadge ($qL + 3) ($qT + 352) ([double]::NaN) ([double]::NaN)
  if ($bgTint.Visibility -eq [System.Windows.Visibility]::Visible) {
    Set-CanvasRect $bgTint $qL $qT $qW $qH
    Set-CanvasRect $bgTintRect 0 0 $qW $qH
    Set-CanvasRect $bgGlow1 (-0.16 * $qW) (-0.34 * $qH) (0.62 * $qW) (0.95 * $qH)
    Set-CanvasRect $bgGlow2 (0.56 * $qW) (0.34 * $qH) (0.58 * $qW) (0.92 * $qH)
    Set-CanvasRect $bgGlow3 (0.16 * $qW) (0.30 * $qH) (0.46 * $qW) (0.62 * $qH)
  }
  if ($bgPaper.Visibility -eq [System.Windows.Visibility]::Visible) { Set-CanvasRect $bgPaper $qL $qT $qW $qH }
  if ($bgPattern.Visibility -eq [System.Windows.Visibility]::Visible) { Set-CanvasRect $bgPattern $qL $qT $qW $qH }
  if ($bgCornerTL.Visibility -eq [System.Windows.Visibility]::Visible) {
    Set-CanvasRect $bgCornerTL ($qL + 12) ($qT + 12) ([double]::NaN) ([double]::NaN)
    Set-CanvasRect $bgCornerTR ($qL + $qW - 108) ($qT + 12) ([double]::NaN) ([double]::NaN)
    Set-CanvasRect $bgCornerBR ($qL + $qW - 108) ($qT + $qH - 108) ([double]::NaN) ([double]::NaN)
    Set-CanvasRect $bgCornerBL ($qL + 12) ($qT + $qH - 108) ([double]::NaN) ([double]::NaN)
  }
  Set-CanvasRect $maids ($qL + $qW - 274) ($qT + $qH - 202) ([double]::NaN) ([double]::NaN)
  # switch button sits left of the outfit figure's head (same spot in the maids canvas)
  $btnWin.Left = $qL + $qW - 198
  $btnWin.Top = $qT + $qH - 182
  if ($win.Visibility -ne [System.Windows.Visibility]::Visible) { $win.Visibility = [System.Windows.Visibility]::Visible }
  if ($win.Opacity -lt 1) { $win.Opacity = 1 }
  if ($maids.Visibility -eq [System.Windows.Visibility]::Visible) {
    if ($btnWin.Visibility -ne [System.Windows.Visibility]::Visible) { $btnWin.Visibility = [System.Windows.Visibility]::Visible }
  } else {
    if ($btnWin.Visibility -ne [System.Windows.Visibility]::Hidden) { $btnWin.Visibility = [System.Windows.Visibility]::Hidden }
  }
  if ($script:LayoutLogged -lt 3) {
    $script:LayoutLogged++
    Write-Log ("layout qoder=({0:0.0},{1:0.0}) {2:0.0}x{3:0.0} scale={4} screen={5}x{6}" -f $qL, $qT, $qW, $qH, $scale, $sw, $sh)
  }
}

$win.Add_SourceInitialized({
  try {
    $helper = [System.Windows.Interop.WindowInteropHelper]::new($win)
    $script:OverlayHwnd = $helper.Handle
    $ex = [MaidNative]::GetWindowLongPtr($script:OverlayHwnd, -20).ToInt64()
    # WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE (click-through, no taskbar, no focus steal)
    $ex = $ex -bor 0x00000020 -bor 0x00000080 -bor 0x08000000
    [void][MaidNative]::SetWindowLongPtr($script:OverlayHwnd, -20, [IntPtr]$ex)
    $script:QoderHwnd = [MaidNative]::FindQoderWindow()
    Write-Log ("source init overlay=0x{0:X} qoder=0x{1:X}" -f $script:OverlayHwnd.ToInt64(), $script:QoderHwnd.ToInt64())
    if ($script:QoderHwnd -ne [IntPtr]::Zero) {
      $helper.Owner = $script:QoderHwnd
      Clear-Topmost $script:QoderHwnd
      try { [System.Windows.Interop.WindowInteropHelper]::new($btnWin).Owner = $script:QoderHwnd } catch { }
    }
    $sw = [MaidNative]::GetSystemMetrics(0)
    $sh = [MaidNative]::GetSystemMetrics(1)
    [void][MaidNative]::SetWindowPos($script:OverlayHwnd, [IntPtr]::Zero, 0, 0, $sw, $sh, 0x0014)
    $script:TrackTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:TrackTimer.Interval = [TimeSpan]::FromMilliseconds(120)
    $script:TrackTimer.Add_Tick({ try { Update-Layout } catch { Write-Log ("layout error: " + $_.Exception.Message) } })
    $script:TrackTimer.Start()
    Update-Layout
  } catch { Write-Log ("source init failed: " + $_.Exception.Message) }
})

$btnWin.Add_SourceInitialized({
  try {
    $bh = [System.Windows.Interop.WindowInteropHelper]::new($btnWin)
    $script:BtnHwnd = $bh.Handle
    $bhEx = [MaidNative]::GetWindowLongPtr($bh.Handle, -20).ToInt64()
    # WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE (no taskbar entry, clicking it never steals focus from Qoder)
    $bhEx = $bhEx -bor 0x00000080 -bor 0x08000000
    [void][MaidNative]::SetWindowLongPtr($bh.Handle, -20, [IntPtr]$bhEx)
    # WS_EX_NOACTIVATE alone does not stop WPF from activating the window on click; the native hook
    # answers WM_MOUSEACTIVATE with MA_NOACTIVATE and turns WM_LBUTTONUP into an outfit switch.
    $btnSrc = [System.Windows.Interop.HwndSource]::FromHwnd($bh.Handle)
    $btnSrc.AddHook([System.Delegate]::CreateDelegate([System.Windows.Interop.HwndSourceHook], [MaidNative].GetMethod("ButtonHook")))
    [MaidNative]::OnButtonClick = [Action]{ try { Show-Outfit (($script:OutfitIndex + 1) % $script:OutfitEls.Count) } catch { } }
    if ($script:QoderHwnd -ne [IntPtr]::Zero) { $bh.Owner = $script:QoderHwnd }
  } catch { Write-Log ("button init failed: " + $_.Exception.Message) }
})

$win.Add_Closed({
  try {
    if (Test-Path -LiteralPath $script:PidFile) {
      $c = Get-Content -LiteralPath $script:PidFile -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($c -eq "$($script:MyPid)") { Remove-Item -LiteralPath $script:PidFile -Force -ErrorAction SilentlyContinue }
    }
  } catch { }
})

try {
  $btnWin.Left = -1000
  $btnWin.Top = -1000
  $btnWin.Show()
  $win.Show()
  [System.Windows.Threading.Dispatcher]::Run()
} catch {
  Write-Log ("fatal: " + $_.Exception.Message)
} finally {
  try {
    if (Test-Path -LiteralPath $script:PidFile) {
      $c = Get-Content -LiteralPath $script:PidFile -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($c -eq "$($script:MyPid)") { Remove-Item -LiteralPath $script:PidFile -Force -ErrorAction SilentlyContinue }
    }
  } catch { }
}
