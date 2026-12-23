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
        private const int WmDisplayChange = 0x007E;
        private const int WmDpiChanged = 0x02E0;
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
        private readonly Action _onSummonToCursorScreen;
        private readonly Func<string> _queryVisibilityMenuTitle;
        private readonly Action _onToggleEdgeTuck;
        private readonly Action _onToggleExpandWidth;
        private readonly Action<EdgeDockSide> _onSnapEdge;
        private readonly Action _onExportWatchlistIcs;
        private readonly Action _onDisplayTopologyChanged;
        private readonly Action _onRequestRebuild;

        private IntPtr _hwnd = IntPtr.Zero;
        private HwndSource? _hwndSource;
        private WinForms.NotifyIcon? _notifyIcon;
        private bool _hotkeyRegistered;
        private bool _displayEventsAttached;

        public TrayAndWin32Controller(
            Window window,
            PaperPulseStore store,
            Action onToggleVisibility,
            Action onSummonToCursorScreen,
            Func<string> queryVisibilityMenuTitle,
            Action onToggleEdgeTuck,
            Action onToggleExpandWidth,
            Action<EdgeDockSide> onSnapEdge,
            Action onExportWatchlistIcs,
            Action onDisplayTopologyChanged,
            Action onRequestRebuild)
        {
            _window = window;
            _store = store;
            _onToggleVisibility = onToggleVisibility;
            _onSummonToCursorScreen = onSummonToCursorScreen;
            _queryVisibilityMenuTitle = queryVisibilityMenuTitle;
            _onToggleEdgeTuck = onToggleEdgeTuck;
            _onToggleExpandWidth = onToggleExpandWidth;
            _onSnapEdge = onSnapEdge;
            _onExportWatchlistIcs = onExportWatchlistIcs;
            _onDisplayTopologyChanged = onDisplayTopologyChanged;
            _onRequestRebuild = onRequestRebuild;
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

            Microsoft.Win32.SystemEvents.DisplaySettingsChanged += OnSystemDisplaySettingsChanged;
            _displayEventsAttached = true;

            InitializeNotifyIcon();
            _store.SystemNotificationRequested += ShowBalloonNotification;
            _store.PropertyChanged += (_, _) => UpdateTrayTooltip();
        }

        private void OnSystemDisplaySettingsChanged(object? sender, EventArgs e)
        {
            _window.Dispatcher.InvokeAsync(_onDisplayTopologyChanged);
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

            var visTitle = _queryVisibilityMenuTitle();
            menu.Items.Add(visTitle, null, (_, _) => _window.Dispatcher.Invoke(_onToggleVisibility));

            menu.Items.Add("缩回 / 展开屏幕侧边感应条", null, (_, _) => _window.Dispatcher.Invoke(_onToggleEdgeTuck));

            var widthTitle = _store.IsExpanded ? "收起为微缩环形窄胶囊" : "展开完整侧边栏";
            menu.Items.Add(widthTitle, null, (_, _) => _window.Dispatcher.Invoke(() =>
            {
                _onSummonToCursorScreen();
                _onToggleExpandWidth();
            }));

            var calItem = new WinForms.ToolStripMenuItem("📅 学术脉搏日历（关注会议 & 投稿记录）")
            {
                Checked = _store.IsShowingCalendarView
            };
            calItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
            {
                _onSummonToCursorScreen();
                _store.ToggleCalendarView();
                _onRequestRebuild();
            });
            menu.Items.Add(calItem);

            menu.Items.Add(new WinForms.ToolStripSeparator());

            var leftItem = new WinForms.ToolStripMenuItem("⇤ 吸附到当前屏幕左侧边缘")
            {
                Checked = _store.Preferences.EdgeDockSide == EdgeDockSide.Left
            };
            leftItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
            {
                _onSummonToCursorScreen();
                _onSnapEdge(EdgeDockSide.Left);
            });
            menu.Items.Add(leftItem);

            var rightItem = new WinForms.ToolStripMenuItem("⇥ 吸附到当前屏幕右侧边缘")
            {
                Checked = _store.Preferences.EdgeDockSide == EdgeDockSide.Right
            };
            rightItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
            {
                _onSummonToCursorScreen();
                _onSnapEdge(EdgeDockSide.Right);
            });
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
                    _onSummonToCursorScreen();
                    _store.OpenQuickAddRevision();
                    _onRequestRebuild();
                }));

            menu.Items.Add("导出全部关注节点日历 (.ics)...", null, (_, _) =>
                _window.Dispatcher.Invoke(_onExportWatchlistIcs));

            var launchItem = new WinForms.ToolStripMenuItem("登录系统时开机自动启动")
            {
                Checked = _store.Preferences.LaunchAtLogin
            };
            launchItem.Click += (_, _) => _window.Dispatcher.Invoke(() =>
            {
                _store.SetLaunchAtLogin(!_store.Preferences.LaunchAtLogin);
                _onRequestRebuild();
            });
            menu.Items.Add(launchItem);

            menu.Items.Add("偏好设置与学科筛选...", null, (_, _) =>
                _window.Dispatcher.Invoke(() =>
                {
                    _onSummonToCursorScreen();
                    _store.IsExpanded = true;
                    _store.IsShowingAddRevision = false;
                    _store.IsShowingSettings = true;
                    _onRequestRebuild();
                }));

            menu.Items.Add(new WinForms.ToolStripSeparator());

            menu.Items.Add("退出 PaperPulse", null, (_, _) =>
                _window.Dispatcher.Invoke(() => Application.Current.Shutdown()));
        }

        public void ApplyPinMode(WindowPinMode mode, bool temporarilyRaisedForSummon = false)
        {
            if (_hwnd == IntPtr.Zero) return;
            switch (mode)
            {
                case WindowPinMode.AlwaysOnTop:
                    _window.Topmost = true;
                    SetWindowPos(_hwnd, HwndTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                    break;
                case WindowPinMode.DesktopPinned:
                    if (temporarilyRaisedForSummon)
                    {
                        _window.Topmost = true;
                        SetWindowPos(_hwnd, HwndTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                    }
                    else
                    {
                        _window.Topmost = false;
                        SetWindowPos(_hwnd, HwndNoTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                        SetWindowPos(_hwnd, HwndBottom, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
                    }
                    break;
                case WindowPinMode.HotkeyOverlay:
                    _window.Topmost = true;
                    SetWindowPos(_hwnd, HwndTopmost, 0, 0, 0, 0, SwpNomove | SwpNosize | SwpNoactivate);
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

        public (double ScaleX, double ScaleY) GetReliableDpiScale()
        {
            if (PresentationSource.FromVisual(_window)?.CompositionTarget is { } target &&
                target.TransformToDevice.M11 > 0.1 && target.TransformToDevice.M22 > 0.1)
            {
                return (target.TransformToDevice.M11, target.TransformToDevice.M22);
            }

            var dpi = System.Windows.Media.VisualTreeHelper.GetDpi(_window);
            var sx = dpi.DpiScaleX > 0.1 ? dpi.DpiScaleX : 1.0;
            var sy = dpi.DpiScaleY > 0.1 ? dpi.DpiScaleY : 1.0;
            return (sx, sy);
        }

        public (System.Collections.Generic.List<MonitorBoundsSnapshot> Monitors, Point CursorDip, bool IsMirrored) QueryAllMonitorsDip()
        {
            var (dpiScaleX, dpiScaleY) = GetReliableDpiScale();
            var allScreens = WinForms.Screen.AllScreens;
            var list = new System.Collections.Generic.List<MonitorBoundsSnapshot>(allScreens.Length);

            for (var i = 0; i < allScreens.Length; i++)
            {
                var sc = allScreens[i];
                var b = sc.Bounds;
                var wa = sc.WorkingArea;
                list.Add(new MonitorBoundsSnapshot
                {
                    Id = string.IsNullOrWhiteSpace(sc.DeviceName) ? $"display-{i}" : sc.DeviceName,
                    IsPrimary = sc.Primary,
                    FullFrame = new ScreenRect2D(b.Left / dpiScaleX, b.Top / dpiScaleY, b.Width / dpiScaleX, b.Height / dpiScaleY),
                    WorkArea = new ScreenRect2D(wa.Left / dpiScaleX, wa.Top / dpiScaleY, wa.Width / dpiScaleX, wa.Height / dpiScaleY)
                });
            }

            var curPx = WinForms.Cursor.Position;
            var curDip = new Point(curPx.X / dpiScaleX, curPx.Y / dpiScaleY);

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

            return (list, curDip, mirrored);
        }

        /// <summary>
        /// Returns DPI-aware WPF logical working area (in DIPs) for the monitor containing or nearest to visibleIslandDip,
        /// plus current cursor position in WPF DIPs.
        /// </summary>
        public (Rect WorkAreaDip, Point CursorDip, bool IsMultiMonitorCloneLikely) QueryScreenMetrics(ScreenRect2D visibleIslandDip)
        {
            var (monitors, curDip, mirrored) = QueryAllMonitorsDip();
            var matched = MultiMonitorPlacementEngine.ResolveScreenForVisibleIsland(visibleIslandDip, monitors);
            if (matched != null)
            {
                var wa = matched.WorkArea;
                return (new Rect(wa.Left, wa.Top, wa.Width, wa.Height), curDip, mirrored);
            }
            return (SystemParameters.WorkArea, curDip, mirrored);
        }

        private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == WmHotkey && wParam.ToInt32() == HotkeyId)
            {
                handled = true;
                _onToggleVisibility();
            }
            else if (msg == WmDisplayChange || msg == WmDpiChanged)
            {
                _window.Dispatcher.InvokeAsync(_onDisplayTopologyChanged);
            }
            return IntPtr.Zero;
        }

        private static string TruncateTrayText(string raw) =>
            raw.Length <= 62 ? raw : raw.Substring(0, 61) + "…";

        public void Dispose()
        {
            if (_displayEventsAttached)
            {
                Microsoft.Win32.SystemEvents.DisplaySettingsChanged -= OnSystemDisplaySettingsChanged;
                _displayEventsAttached = false;
            }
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
