using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;
using WinForms = System.Windows.Forms;
using Drawing = System.Drawing;

namespace PaperPulse.Windows.Interop
{
    public sealed class TrayAndWin32Controller : IDisposable
    {
        private const int WmHotkey = 0x0312;
        private const int HotkeyId = 0x5050; // 'PP'
        private const uint ModControl = 0x0002;
        private const uint ModShift = 0x0004;
        private const uint VkD = 0x44;

        private const int GwlExStyle = -20;
        private const int WsExToolWindow = 0x00000080;

        private static readonly IntPtr HwndTopmost = new IntPtr(-1);
        private static readonly IntPtr HwndNoTopmost = new IntPtr(-2);
        private static readonly IntPtr HwndBottom = new IntPtr(1);
        private const uint SwpNomove = 0x0002;
        private const uint SwpNosize = 0x0001;
        private const uint SwpNoactivate = 0x0010;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr hWnd, int nIndex);

        [DllImport("user32.dll")]
        private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int x, int y, int cx, int cy, uint uFlags);

        private readonly Window _window;
        private readonly PaperPulseStore _store;
        private readonly Action _onToggleVisibility;
        private readonly Action _onToggleEdgeTuck;
        private readonly Action _onToggleExpandWidth;
        private readonly Action<EdgeDockSide> _onSnapEdge;
        private readonly Action _onExportWatchlistIcs;

        private IntPtr _hwnd = IntPtr.Zero;
        private HwndSource? _hwndSource;
        private WinForms.NotifyIcon? _notifyIcon;
        private bool _hotkeyRegistered;

        public TrayAndWin32Controller(
            Window window,
            PaperPulseStore store,
            Action onToggleVisibility,
            Action onToggleEdgeTuck,
            Action onToggleExpandWidth,
            Action<EdgeDockSide> onSnapEdge,
            Action onExportWatchlistIcs)
        {
            _window = window;
            _store = store;
            _onToggleVisibility = onToggleVisibility;
            _onToggleEdgeTuck = onToggleEdgeTuck;
            _onToggleExpandWidth = onToggleExpandWidth;
            _onSnapEdge = onSnapEdge;
            _onExportWatchlistIcs = onExportWatchlistIcs;
        }

        public void Initialize(bool enableSystemTrayAndHotKey = true)
        {
            var helper = new WindowInteropHelper(_window);
            _hwnd = helper.EnsureHandle();

            // Apply WS_EX_TOOLWINDOW so floating widget stays out of Alt+Tab switcher cleanly
            var exStyle = GetWindowLong(_hwnd, GwlExStyle);
            SetWindowLong(_hwnd, GwlExStyle, exStyle | WsExToolWindow);

            if (!enableSystemTrayAndHotKey) return;

            _hwndSource = HwndSource.FromHwnd(_hwnd);
            _hwndSource?.AddHook(WndProc);

            // Register system-wide Ctrl+Shift+D global hotkey (zero admin/UAC prompt)
            _hotkeyRegistered = RegisterHotKey(_hwnd, HotkeyId, ModControl | ModShift, VkD);

            InitializeNotifyIcon();
            _store.SystemNotificationRequested += ShowBalloonNotification;
            _store.PropertyChanged += (_, _) => UpdateTrayTooltip();
        }

        private void InitializeNotifyIcon()
        {
            Drawing.Icon? trayIcon = null;
            try
            {
                var exePath = Environment.ProcessPath;
                if (!string.IsNullOrEmpty(exePath) && File.Exists(exePath))
                {
                    trayIcon = Drawing.Icon.ExtractAssociatedIcon(exePath);
                }
                if (trayIcon == null)
                {
                    var icoUri = new Uri("pack://application:,,,/Assets/AppIcon.ico", UriKind.Absolute);
                    var streamInfo = Application.GetResourceStream(icoUri);
                    if (streamInfo?.Stream != null)
                    {
                        trayIcon = new Drawing.Icon(streamInfo.Stream);
                    }
                }
            }
            catch
            {
                trayIcon = Drawing.SystemIcons.Application;
            }

            _notifyIcon = new WinForms.NotifyIcon
            {
                Icon = trayIcon ?? Drawing.SystemIcons.Application,
                Visible = true,
                Text = TruncateTrayText($"PaperPulse · {_store.TraySummaryText}")
            };

            _notifyIcon.MouseUp += (_, e) =>
            {
                if (e.Button == WinForms.MouseButtons.Left)
                {
                    _window.Dispatcher.Invoke(_onToggleVisibility);
                }
            };

            _notifyIcon.ContextMenuStrip = BuildContextMenu();
            _notifyIcon.ContextMenuStrip.Opening += (_, _) =>
            {
                // Refresh checkmarks dynamically before opening
                RebuildContextMenuItems(_notifyIcon.ContextMenuStrip);
            };
        }

        public void ShowWpfContextMenuAtCursor()
        {
            if (_notifyIcon?.ContextMenuStrip == null) return;
            RebuildContextMenuItems(_notifyIcon.ContextMenuStrip);
            _notifyIcon.ContextMenuStrip.Show(WinForms.Cursor.Position);
        }

        private WinForms.ContextMenuStrip BuildContextMenu()
        {
            var menu = new WinForms.ContextMenuStrip();
            RebuildContextMenuItems(menu);
            return menu;
        }

        private void RebuildContextMenuItems(WinForms.ContextMenuStrip menu)
        {
            menu.Items.Clear();

            var visTitle = !_window.IsVisible
                ? "显示 PaperPulse 悬浮面板 (Ctrl+Shift+D)"
                : "隐藏至系统托盘 (Ctrl+Shift+D)";
            menu.Items.Add(visTitle, null, (_, _) => _window.Dispatcher.Invoke(_onToggleVisibility));

            menu.Items.Add("缩回 / 展开屏幕侧边感应条", null, (_, _) => _window.Dispatcher.Invoke(_onToggleEdgeTuck));

            var widthTitle = _store.IsExpanded ? "收起为微缩环形窄胶囊" : "展开完整侧边栏";
            menu.Items.Add(widthTitle, null, (_, _) => _window.Dispatcher.Invoke(_onToggleExpandWidth));

            var calItem = new WinForms.ToolStripMenuItem("📅 学术脉搏日历（关注会议 & 投稿记录）")
            {
                Checked = _store.IsShowingCalendarView
            };
            calItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
            {
                if (!_window.IsVisible) _onToggleVisibility();
                _store.ToggleCalendarView();
            });
            menu.Items.Add(calItem);

            menu.Items.Add(new WinForms.ToolStripSeparator());

            var leftItem = new WinForms.ToolStripMenuItem("⇤ 吸附到屏幕左侧边缘")
            {
                Checked = _store.Preferences.EdgeDockSide == EdgeDockSide.Left
            };
            leftItem.Click += (_, _) => _window.Dispatcher.Invoke(() => _onSnapEdge(EdgeDockSide.Left));
            menu.Items.Add(leftItem);

            var rightItem = new WinForms.ToolStripMenuItem("⇥ 吸附到屏幕右侧边缘")
            {
                Checked = _store.Preferences.EdgeDockSide == EdgeDockSide.Right
            };
            rightItem.Click += (_, _) => _window.Dispatcher.Invoke(() => _onSnapEdge(EdgeDockSide.Right));
            menu.Items.Add(rightItem);

            var autoHideItem = new WinForms.ToolStripMenuItem("贴边时鼠标离开自动缩回边缘")
            {
                Checked = _store.Preferences.AutoHideWhenDocked
            };
            autoHideItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
            {
                _store.Preferences.AutoHideWhenDocked = !_store.Preferences.AutoHideWhenDocked;
                if (_store.Preferences.AutoHideWhenDocked && _store.Preferences.EdgeDockSide == EdgeDockSide.None)
                {
                    _onSnapEdge(EdgeDockSide.Left);
                }
                _store.SavePreferences();
            });
            menu.Items.Add(autoHideItem);

            menu.Items.Add(new WinForms.ToolStripSeparator());

            foreach (var mode in new[] { WindowPinMode.AlwaysOnTop, WindowPinMode.DesktopPinned, WindowPinMode.HotkeyOverlay })
            {
                var captured = mode;
                var mItem = new WinForms.ToolStripMenuItem(captured.Title())
                {
                    Checked = _store.Preferences.WindowPinMode == captured
                };
                mItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
                {
                    _store.Preferences.WindowPinMode = captured;
                    _store.SavePreferences();
                    ApplyPinMode(captured);
                    _store.ShowToast($"窗口模式：{captured.Title()}");
                });
                menu.Items.Add(mItem);
            }

            menu.Items.Add(new WinForms.ToolStripSeparator());

            menu.Items.Add("立即同步最新 CCF 与特刊数据", null, (_, _) =>
                _window.Dispatcher.Invoke(async () => await _store.RefreshRemoteFeedsAsync(silent: false)));

            menu.Items.Add("新建科研工作 / 记录投稿历程...", null, (_, _) =>
                _window.Dispatcher.Invoke(() =>
                {
                    if (!_window.IsVisible) _window.Show();
                    _store.OpenQuickAddRevision();
                }));

            menu.Items.Add("导出全部关注节点日历 (.ics)...", null, (_, _) =>
                _window.Dispatcher.Invoke(_onExportWatchlistIcs));

            menu.Items.Add("偏好设置与学科筛选...", null, (_, _) =>
                _window.Dispatcher.Invoke(() =>
                {
                    if (!_window.IsVisible) _window.Show();
                    _store.IsExpanded = true;
                    _store.IsShowingAddRevision = false;
                    _store.IsShowingSettings = true;
                }));

            menu.Items.Add(new WinForms.ToolStripSeparator());

            menu.Items.Add("退出 PaperPulse", null, (_, _) =>
                _window.Dispatcher.Invoke(() => Application.Current.Shutdown()));
        }

        public void ApplyPinMode(WindowPinMode mode)
        {
            if (_hwnd == IntPtr.Zero) return;
            switch (mode)
            {
                case WindowPinMode.AlwaysOnTop:
                    _window.Topmost = true;
                    SetWindowPos(_hwnd, HwndTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                    break;
                case WindowPinMode.DesktopPinned:
                    _window.Topmost = false;
                    SetWindowPos(_hwnd, HwndNoTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                    SetWindowPos(_hwnd, HwndBottom, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                    break;
                case WindowPinMode.HotkeyOverlay:
                    _window.Topmost = true;
                    break;
            }
        }

        public void SendToDesktopBottomIfPinned()
        {
            if (_hwnd != IntPtr.Zero && _store.Preferences.WindowPinMode == WindowPinMode.DesktopPinned)
            {
                SetWindowPos(_hwnd, HwndBottom, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
            }
        }

        public void ShowBalloonNotification(string title, string body)
        {
            if (_notifyIcon == null) return;
            _notifyIcon.BalloonTipTitle = title;
            _notifyIcon.BalloonTipText = body;
            _notifyIcon.BalloonTipIcon = WinForms.ToolTipIcon.Info;
            _notifyIcon.ShowBalloonTip(4500);
        }

        public void UpdateTrayTooltip()
        {
            if (_notifyIcon == null) return;
            _notifyIcon.Text = TruncateTrayText($"PaperPulse · {_store.TraySummaryText}");
        }

        /// <summary>
        /// Returns DPI-aware WPF logical working area (in DIPs) for the monitor containing or nearest to windowRectDip,
        /// plus current cursor position in WPF DIPs.
        /// </summary>
        public (Rect WorkAreaDip, Point CursorDip, bool IsMultiMonitorCloneLikely) QueryScreenMetrics(Rect windowRectDip)
        {
            var dpiScaleX = 1.0;
            var dpiScaleY = 1.0;
            if (PresentationSource.FromVisual(_window)?.CompositionTarget is { } target)
            {
                dpiScaleX = target.TransformToDevice.M11;
                dpiScaleY = target.TransformToDevice.M22;
            }

            var centerPx = new Drawing.Point(
                (int)Math.Round((windowRectDip.Left + windowRectDip.Width * 0.5) * dpiScaleX),
                (int)Math.Round((windowRectDip.Top + windowRectDip.Height * 0.5) * dpiScaleY));

            var screen = WinForms.Screen.FromPoint(centerPx);
            var wa = screen.WorkingArea;
            var workDip = new Rect(
                wa.Left / dpiScaleX,
                wa.Top / dpiScaleY,
                wa.Width / dpiScaleX,
                wa.Height / dpiScaleY);

            var curPx = WinForms.Cursor.Position;
            var curDip = new Point(curPx.X / dpiScaleX, curPx.Y / dpiScaleY);

            // Detect screen mirroring (two displays sharing identical bounds origin)
            var allScreens = WinForms.Screen.AllScreens;
            var mirrored = false;
            for (var i = 0; i < allScreens.Length; i++)
            {
                for (var j = i + 1; j < allScreens.Length; j++)
                {
                    if (allScreens[i].Bounds == allScreens[j].Bounds)
                    {
                        mirrored = true;
                        break;
                    }
                }
            }

            return (workDip, curDip, mirrored);
        }

        private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == WmHotkey && wParam.ToInt32() == HotkeyId)
            {
                handled = true;
                _onToggleVisibility();
            }
            return IntPtr.Zero;
        }

        private static string TruncateTrayText(string raw) =>
            raw.Length <= 62 ? raw : raw.Substring(0, 61) + "…";

        public void Dispose()
        {
            if (_hotkeyRegistered && _hwnd != IntPtr.Zero)
            {
                UnregisterHotKey(_hwnd, HotkeyId);
                _hotkeyRegistered = false;
            }
            if (_hwndSource != null)
            {
                _hwndSource.RemoveHook(WndProc);
                _hwndSource = null;
            }
            if (_notifyIcon != null)
            {
                _notifyIcon.Visible = false;
                _notifyIcon.Dispose();
                _notifyIcon = null;
            }
        }
    }
}
