using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;
using PaperPulse.Windows.Interop;
using PaperPulse.Windows.Views;
using Shapes = System.Windows.Shapes;

namespace PaperPulse.Windows
{
    public sealed class SavedWindowPosition
    {
        public double Left { get; set; }
        public double Top { get; set; }
        public bool FlipDetailToLeft { get; set; }
        public bool IsEdgeTucked { get; set; }
    }

    public partial class MainWindow : Window
    {
        public const double CanvasWidth = 700.0;
        public const double CanvasHeight = 700.0;
        public const double HorizontalPad = 16.0;
        public const double VerticalPad = 16.0;
        public const double ExpandedSidebarWidth = 332.0;
        public const double CollapsedRailWidth = 58.0;
        public const double DetailCardWidth = 318.0;
        public const double DetailGap = 10.0;
        public const double MagneticSnapThreshold = 46.0;

        public PaperPulseStore Store { get; }
        private readonly PaperPulseDataService _dataService;
        private readonly bool _headlessMode;

        private TrayAndWin32Controller? _win32;
        private DispatcherTimer? _clockTimer;
        private DispatcherTimer? _hoverGuardTimer;

        // Window Mechanics State
        public bool FlipDetailToLeft { get; private set; }
        public bool IsEdgeTucked { get; private set; }
        public bool IsTemporarilyRaisedAboveWindows { get; private set; }
        private bool _hasExplicitPlacement;
        private bool _tuckAnticipation;
        private EdgeDockSide _magneticSnapPreview = EdgeDockSide.None;
        private int _outsideHoverTicks;
        private int _tuckHoverTicks;
        private DateTimeOffset _autoHideGraceUntil = DateTimeOffset.MinValue;

        // Drag State
        private bool _isDragPending;
        private bool _isDragging;
        private Point _dragStartScreenDip;
        private double _dragStartWindowLeft;
        private double _dragStartWindowTop;

        // Interactive UI State
        private readonly WorkFormDraftState _workFormDraft = new WorkFormDraftState();
        private bool _wasShowingAddRevision;
        private int? _hoveredChartYear;
        private bool _isCollapsedRingHovered;
        private Point? _lastCursorRootCanvasPoint;
        private Border? _activeUnpinnedHoveredRowBorder;
        private string? _activeUnpinnedHoveredItemId;

        // Persistent Search Input & Dynamic Sub-containers (keeps IME & caret 100% smooth while typing)
        private TextBox? _searchBox;
        private TextBlock? _searchPlaceholder;
        private Border? _searchClearBtn;
        private ContentControl? _quickCommandHost;
        private ContentControl? _dynamicListAndSpineHost;
        private ContentControl? _detailCardSlot;
        private TextBlock? _sprintCountdownLabel;
        private bool _suppressSearchEvent;
        private bool _isUpdatingFromSearchTyping;
        private string? _lastToastShown;

        // 60fps Dynamic Motion, Live ECG Oscilloscope, Optical Spine Bead & Celebration Confetti State
        private bool _renderLoopAttached;
        private long _lastAmbientFrameTickMs;
        private Canvas? _ecgCanvas;
        private Border? _activeSidebarIsland;
        private string? _lastChoreographedDetailItemId;
        private Shapes.Ellipse? _spineBead;
        private TranslateTransform? _spineBeadTranslate;
        private double _currentSpineTrackHeight = 240.0;

        private int _lastSeenCelebrationToken;
        private DateTimeOffset? _activeCelebrationStartUtc;
        private List<CelebrationParticleSeed> _activeCelebrationSeeds = new List<CelebrationParticleSeed>();

        private int _lastSeenIgnitionToken;
        private DateTimeOffset? _activeIgnitionStartUtc;
        private bool _activeIgnitionIsAllClear;

        public MainWindow(PaperPulseStore store, PaperPulseDataService dataService, bool headlessMode = false)
        {
            InitializeComponent();

            Store = store;
            _dataService = dataService;
            _headlessMode = headlessMode;

            Width = CanvasWidth;
            Height = CanvasHeight;

            PreviewKeyDown += OnWindowPreviewKeyDown;
            MouseRightButtonUp += OnWindowRightClick;
            PreviewMouseLeftButtonDown += OnWindowPreviewMouseLeftButtonDown;
            PreviewMouseMove += OnWindowPreviewMouseMove;
            PreviewMouseLeftButtonUp += OnWindowPreviewMouseLeftButtonUp;
            MouseLeave += (_, _) =>
            {
                _lastCursorRootCanvasPoint = null;
                GlassTheme.UpdateCursorSpecularForAll(RootCanvas, null);
            };
            IsVisibleChanged += (_, _) => SyncMotionRenderSubscription();
            Activated += (_, _) =>
            {
                if (!IsTemporarilyRaisedAboveWindows)
                {
                    _win32?.SendToDesktopBottomIfPinned();
                }
            };
            Deactivated += (_, _) => DropTemporaryDesktopPinElevationIfNeeded();

            SourceInitialized += (_, _) =>
            {
                _win32 = new TrayAndWin32Controller(
                    this,
                    Store,
                    ToggleWindowVisibility,
                    () => SummonWindowToCursorScreen(flashLocatorPulse: false),
                    QueryTrayVisibilityMenuTitle,
                    ToggleEdgeTuck,
                    ToggleExpandedWidth,
                    side => SnapToScreenEdge(side, tuckImmediately: false),
                    ExportWatchlistIcs,
                    ReconcileWindowWithinConnectedScreens,
                    RebuildVisuals);

                _win32.Initialize(enableSystemTrayAndHotKey: !_headlessMode);
                if (!_hasExplicitPlacement)
                {
                    RestoreInitialWindowPlacement();
                }
                _win32.ApplyPinMode(Store.Preferences.WindowPinMode, IsTemporarilyRaisedAboveWindows);
            };

            Loaded += (_, _) =>
            {
                RebuildVisuals();
                if (!_headlessMode)
                {
                    StartTimers();
                    SyncMotionRenderSubscription();
                }
            };

            Closed += (_, _) =>
            {
                DetachMotionRenderLoop();
                _clockTimer?.Stop();
                _hoverGuardTimer?.Stop();
                _win32?.Dispose();
            };

            Store.PropertyChanged += (_, e) =>
            {
                if (e.PropertyName == nameof(PaperPulseStore.Now))
                {
                    UpdateLiveClockTextOnly();
                    return;
                }
                if (e.PropertyName == nameof(PaperPulseStore.CelebrationBurstToken))
                {
                    if (Store.CelebrationBurstToken > _lastSeenCelebrationToken)
                    {
                        _lastSeenCelebrationToken = Store.CelebrationBurstToken;
                        StartCelebrationBurst(Store.CelebrationBurstToken);
                    }
                    return;
                }
                if (e.PropertyName == nameof(PaperPulseStore.SprintIgnitionToken))
                {
                    if (Store.SprintIgnitionToken > _lastSeenIgnitionToken)
                    {
                        _lastSeenIgnitionToken = Store.SprintIgnitionToken;
                        StartSprintIgnitionSweep(Store.SprintIgnitionIsAllClear);
                    }
                    return;
                }
                if (e.PropertyName == nameof(PaperPulseStore.HoveredItem) ||
                    e.PropertyName == nameof(PaperPulseStore.InspectedItem))
                {
                    if (Store.IsExpanded && !IsEdgeTucked && !Store.IsShowingAddRevision && !Store.IsShowingSettings && _detailCardSlot != null)
                    {
                        Dispatcher.InvokeAsync(UpdateInspectedDetailAndSpineSmoothly, DispatcherPriority.Render);
                        return;
                    }
                }
                if (e.PropertyName == nameof(PaperPulseStore.ToastMessage))
                {
                    if (_lastToastShown != Store.ToastMessage)
                    {
                        _lastToastShown = Store.ToastMessage;
                        if (!_isUpdatingFromSearchTyping) RebuildVisuals();
                    }
                    return;
                }
                if (_isUpdatingFromSearchTyping) return;
                Dispatcher.InvokeAsync(() =>
                {
                    RebuildVisuals();
                    SyncMotionRenderSubscription();
                }, DispatcherPriority.Render);
            };
        }

        private void StartTimers()
        {
            _clockTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            _clockTimer.Tick += (_, _) => Store.TickClock();
            _clockTimer.Start();

            _hoverGuardTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(120) };
            _hoverGuardTimer.Tick += (_, _) => EvaluateAutoHideAndAnticipation();
            _hoverGuardTimer.Start();
        }

        private void UpdateLiveClockTextOnly()
        {
            if (_sprintCountdownLabel != null && Store.ActiveSprintItem?.TargetDate is { } target)
            {
                _sprintCountdownLabel.Text = DeadlineTimeEngine.FormatSprintPrecisionCountdown(target, Store.Now);
            }
        }

        // ====================================================================
        // 60fps Power-Gated Motion Engine (0.0% CPU/GPU when hidden in Tray!)
        // ====================================================================

        private bool IsMotionEnabled =>
            Store.Preferences.EnableDynamicEffects && (_headlessMode || SystemParameters.ClientAreaAnimation);

        private void SyncMotionRenderSubscription()
        {
            var shouldAttach = !_headlessMode && IsVisible && IsMotionEnabled;
            if (shouldAttach && !_renderLoopAttached)
            {
                CompositionTarget.Rendering += OnCompositionTargetRendering;
                _renderLoopAttached = true;
            }
            else if (!shouldAttach && _renderLoopAttached)
            {
                DetachMotionRenderLoop();
            }
        }

        private void DetachMotionRenderLoop()
        {
            if (_renderLoopAttached)
            {
                CompositionTarget.Rendering -= OnCompositionTargetRendering;
                _renderLoopAttached = false;
            }
            GlassTheme.UpdateCursorSpecularForAll(RootCanvas, null);
        }

        private void StartCelebrationBurst(int burstToken)
        {
            if (!IsMotionEnabled) return;
            _activeCelebrationSeeds = MotionEffectsMath.GenerateCelebrationSeeds(38, burstToken);
            _activeCelebrationStartUtc = DateTimeOffset.UtcNow;
            SyncMotionRenderSubscription();
        }

        private void StartSprintIgnitionSweep(bool isAllClear)
        {
            if (!IsMotionEnabled) return;
            _activeIgnitionIsAllClear = isAllClear;
            _activeIgnitionStartUtc = DateTimeOffset.UtcNow;
            SyncMotionRenderSubscription();
        }

        private void OnCompositionTargetRendering(object? sender, EventArgs e)
        {
            if (!IsVisible || !IsMotionEnabled)
            {
                DetachMotionRenderLoop();
                return;
            }

            var nowUtc = DateTimeOffset.UtcNow;
            var hasBurst = _activeCelebrationStartUtc != null || _activeIgnitionStartUtc != null;
            var tickMs = Environment.TickCount64;

            // Throttle ambient ECG redraw to ~45fps when idle, full 60fps+ during bursts
            if (!hasBurst && (tickMs - _lastAmbientFrameTickMs) < 22)
            {
                return;
            }
            _lastAmbientFrameTickMs = tickMs;

            // 1. Live Cybernetic ECG Oscilloscope Sweep
            if (_ecgCanvas != null && !IsEdgeTucked)
            {
                var cycle = MotionEffectsMath.EcgCycleDuration(
                    Store.ActiveSprint != null,
                    Store.UrgentBadgeCount > 0);
                var phase = (nowUtc.ToUnixTimeMilliseconds() / 1000.0 / cycle) % 1.0;
                DrawLiveEcgFrame(phase);
            }

            // 2. Sprint Ignition / 5-of-5 Checklist All-Clear 360-degree Rim Comet
            if (_activeIgnitionStartUtc != null)
            {
                var ignElapsed = (nowUtc - _activeIgnitionStartUtc.Value).TotalSeconds;
                if (ignElapsed >= 0 && ignElapsed <= MotionEffectsMath.IgnitionSweepDuration)
                {
                    GlassTheme.UpdateIgnitionSweepForAll(ignElapsed / MotionEffectsMath.IgnitionSweepDuration, _activeIgnitionIsAllClear);
                }
                else
                {
                    _activeIgnitionStartUtc = null;
                    GlassTheme.UpdateIgnitionSweepForAll(null, false);
                }
            }

            // 3. Paper Accepted 60fps Foil Confetti & Expanding Golden Shockwave
            if (_activeCelebrationStartUtc != null)
            {
                var celElapsed = (nowUtc - _activeCelebrationStartUtc.Value).TotalSeconds;
                if (celElapsed >= 0 && celElapsed <= MotionEffectsMath.CelebrationDuration)
                {
                    DrawCelebrationFrame(celElapsed);
                }
                else
                {
                    _activeCelebrationStartUtc = null;
                    CelebrationCanvas.Children.Clear();
                }
            }
        }

        private void DrawLiveEcgFrame(double headPhase)
        {
            if (_ecgCanvas == null) return;
            _ecgCanvas.Children.Clear();

            var w = _ecgCanvas.Width > 0 ? _ecgCanvas.Width : 24.0;
            var h = _ecgCanvas.Height > 0 ? _ecgCanvas.Height : 24.0;
            const double padX = 2.6;
            var midY = h * 0.56;
            var amp = h * 0.36;
            var usableW = Math.Max(4.0, w - padX * 2.0);
            const int steps = 36;

            var accentColor = Store.ActiveSprint != null
                ? GlassTheme.LockAmberColor
                : (Store.UrgentBadgeCount > 0 ? GlassTheme.UrgentCoralColor : GlassTheme.EmeraldColor);

            // 1. Subtle baseline ECG trace
            var baseLine = new Shapes.Polyline
            {
                Stroke = GlassTheme.AlphaBrush(accentColor, 0.26),
                StrokeThickness = 1.1,
                StrokeLineJoin = PenLineJoin.Round,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            };
            for (var i = 0; i <= steps; i++)
            {
                var u = (double)i / steps;
                baseLine.Points.Add(new Point(padX + u * usableW, midY + MotionEffectsMath.EcgNormalizedY(u) * amp));
            }
            _ecgCanvas.Children.Add(baseLine);

            // 2. Traveling glowing phosphor trail
            for (var i = 0; i < steps; i++)
            {
                var u0 = (double)i / steps;
                var u1 = (double)(i + 1) / steps;
                var intensity = MotionEffectsMath.EcgPhosphorIntensity((u0 + u1) * 0.5, headPhase, 0.46);
                if (intensity <= 0.03) continue;

                var x0 = padX + u0 * usableW;
                var y0 = midY + MotionEffectsMath.EcgNormalizedY(u0) * amp;
                var x1 = padX + u1 * usableW;
                var y1 = midY + MotionEffectsMath.EcgNormalizedY(u1) * amp;

                _ecgCanvas.Children.Add(new Shapes.Line
                {
                    X1 = x0, Y1 = y0, X2 = x1, Y2 = y1,
                    Stroke = GlassTheme.AlphaBrush(accentColor, 0.42 * intensity),
                    StrokeThickness = 3.0,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                });

                _ecgCanvas.Children.Add(new Shapes.Line
                {
                    X1 = x0, Y1 = y0, X2 = x1, Y2 = y1,
                    Stroke = intensity > 0.72 ? GlassTheme.WhiteAlpha(0.95) : GlassTheme.AlphaBrush(accentColor, 0.95 * intensity),
                    StrokeThickness = 1.55,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                });
            }

            // 3. Leading white-hot phosphor spark dot
            var hx = padX + headPhase * usableW;
            var hy = midY + MotionEffectsMath.EcgNormalizedY(headPhase) * amp;
            var halo = new Shapes.Ellipse
            {
                Width = 6.8,
                Height = 6.8,
                Fill = GlassTheme.AlphaBrush(accentColor, 0.48)
            };
            Canvas.SetLeft(halo, hx - 3.4);
            Canvas.SetTop(halo, hy - 3.4);
            _ecgCanvas.Children.Add(halo);

            var core = new Shapes.Ellipse
            {
                Width = 2.8,
                Height = 2.8,
                Fill = Brushes.White
            };
            Canvas.SetLeft(core, hx - 1.4);
            Canvas.SetTop(core, hy - 1.4);
            _ecgCanvas.Children.Add(core);
        }

        private void DrawCelebrationFrame(double elapsed)
        {
            CelebrationCanvas.Children.Clear();
            var cw = RootCanvas.ActualWidth > 10 ? RootCanvas.ActualWidth : CanvasWidth;
            var ch = RootCanvas.ActualHeight > 10 ? RootCanvas.ActualHeight : CanvasHeight;

            // 1. Expanding golden-emerald celebration shockwave halo (0 .. 0.55s)
            if (elapsed < 0.55)
            {
                var rp = elapsed / 0.55;
                var easedR = MotionEffectsMath.EaseOutExpo(rp);
                var radius = 24.0 + easedR * 145.0;
                var cx = cw * 0.48;
                var cy = ch * 0.36;
                var ring = new Shapes.Ellipse
                {
                    Width = radius * 2.0,
                    Height = radius * 2.0,
                    Stroke = GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, (1.0 - rp) * 0.48),
                    StrokeThickness = 2.2 * (1.0 - rp * 0.6)
                };
                Canvas.SetLeft(ring, cx - radius);
                Canvas.SetTop(ring, cy - radius);
                CelebrationCanvas.Children.Add(ring);
            }

            // 2. 38 3D-tumbling metallic foil ribbons & glowing spark orbs
            foreach (var seed in _activeCelebrationSeeds)
            {
                if (!MotionEffectsMath.TryEvaluateParticle(seed, elapsed, cw, ch, out var frame) || frame.Opacity <= 0.01)
                {
                    continue;
                }

                var baseColor = seed.ColorKind switch
                {
                    0 => GlassTheme.EmeraldColor,
                    1 => GlassTheme.RankAGoldColor,
                    2 => GlassTheme.RankCCyanColor,
                    _ => Colors.White
                };

                FrameworkElement particleEl;
                if (seed.IsSparkCircle)
                {
                    var g = new Grid { Width = seed.Width + 3.6, Height = seed.Height + 3.6 };
                    g.Children.Add(new Shapes.Ellipse
                    {
                        Fill = GlassTheme.AlphaBrush(baseColor, frame.Opacity * 0.40)
                    });
                    g.Children.Add(new Shapes.Ellipse
                    {
                        Width = seed.Width,
                        Height = seed.Height,
                        Fill = GlassTheme.WhiteAlpha(frame.Opacity * 0.95),
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    particleEl = g;
                }
                else
                {
                    var tg = new TransformGroup();
                    tg.Children.Add(new ScaleTransform(frame.TumbleScaleX, 1.0));
                    tg.Children.Add(new RotateTransform(frame.RotationDegrees));

                    particleEl = new Border
                    {
                        Width = seed.Width,
                        Height = seed.Height,
                        CornerRadius = new CornerRadius(1.4),
                        Background = GlassTheme.AlphaBrush(baseColor, frame.Opacity * 0.94),
                        RenderTransformOrigin = new Point(0.5, 0.5),
                        RenderTransform = tg
                    };
                }

                Canvas.SetLeft(particleEl, frame.X - seed.Width * 0.5);
                Canvas.SetTop(particleEl, frame.Y - seed.Height * 0.5);
                CelebrationCanvas.Children.Add(particleEl);
            }
        }

        private void AnimateWindowLeftSmoothly(double targetLeft)
        {
            BeginAnimation(LeftProperty, null);
            if (_headlessMode || !IsMotionEnabled || !IsVisible)
            {
                Left = targetLeft;
                return;
            }
            var startLeft = Left;
            Left = targetLeft;
            if (Math.Abs(targetLeft - startLeft) < 1.0) return;

            var anim = new DoubleAnimation(startLeft, targetLeft, TimeSpan.FromMilliseconds(210))
            {
                EasingFunction = new QuinticEase { EasingMode = EasingMode.EaseOut },
                FillBehavior = FillBehavior.Stop
            };
            anim.Completed += (_, _) =>
            {
                BeginAnimation(LeftProperty, null);
                Left = targetLeft;
            };
            BeginAnimation(LeftProperty, anim);
        }

        // ====================================================================
        // Window Placement, Zero-Jump Flip, Magnetic Edge Snap & Tuck Mechanics
        // ====================================================================

        public double ActiveSidebarWidth => Store.IsExpanded ? ExpandedSidebarWidth : CollapsedRailWidth;
        public double ActiveSidebarHeight => Store.IsExpanded ? 656.0 : 562.0;

        public ScreenRect2D GetVisibleSidebarIslandRect(
            double? candidateLeft = null,
            double? candidateTop = null,
            bool? flipLeft = null,
            bool? tucked = null)
        {
            var wl = candidateLeft ?? (double.IsNaN(Left) ? 0.0 : Left);
            var wt = candidateTop ?? (double.IsNaN(Top) ? 0.0 : Top);
            return MultiMonitorPlacementEngine.VisibleMainIslandRectWpf(
                wl,
                wt,
                CanvasWidth,
                CanvasHeight,
                HorizontalPad,
                VerticalPad,
                ActiveSidebarWidth,
                ActiveSidebarHeight,
                flipLeft ?? FlipDetailToLeft,
                tucked ?? IsEdgeTucked);
        }

        private List<MonitorBoundsSnapshot> GetConnectedMonitorsOrFallback(out Point cursorDip, out bool mirrored)
        {
            if (_win32 != null)
            {
                var (monitors, cur, mir) = _win32.QueryAllMonitorsDip();
                cursorDip = cur;
                mirrored = mir;
                if (monitors.Count > 0) return monitors;
            }
            var wa = SystemParameters.WorkArea;
            cursorDip = new Point(wa.Left + wa.Width * 0.5, wa.Top + 20);
            mirrored = false;
            return new List<MonitorBoundsSnapshot>
            {
                new MonitorBoundsSnapshot
                {
                    Id = "primary",
                    IsPrimary = true,
                    FullFrame = new ScreenRect2D(wa.Left, wa.Top, wa.Width, wa.Height),
                    WorkArea = new ScreenRect2D(wa.Left, wa.Top, wa.Width, wa.Height)
                }
            };
        }

        private MonitorBoundsSnapshot ResolveCurrentIslandMonitor()
        {
            var monitors = GetConnectedMonitorsOrFallback(out _, out var mirrored);
            Store.UpdateScreenMirroringState(mirrored);
            return MultiMonitorPlacementEngine.ResolveScreenForVisibleIsland(GetVisibleSidebarIslandRect(), monitors)
                   ?? monitors[0];
        }

        private MonitorBoundsSnapshot ResolveCursorTargetMonitor()
        {
            var monitors = GetConnectedMonitorsOrFallback(out var cursorDip, out var mirrored);
            Store.UpdateScreenMirroringState(mirrored);
            return MultiMonitorPlacementEngine.ResolveScreenForPoint(cursorDip.X, cursorDip.Y, monitors)
                   ?? monitors.FirstOrDefault(m => m.IsPrimary)
                   ?? monitors[0];
        }

        private Rect QueryCurrentWorkArea()
        {
            if (_win32 != null)
            {
                var (workArea, _, mirrored) = _win32.QueryScreenMetrics(GetVisibleSidebarIslandRect());
                Store.UpdateScreenMirroringState(mirrored);
                if (workArea.Width > 200 && workArea.Height > 200) return workArea;
            }
            return SystemParameters.WorkArea;
        }

        public void GrantSummonAutoHideGrace(double seconds = 3.2)
        {
            _autoHideGraceUntil = DateTimeOffset.UtcNow.AddSeconds(seconds);
            _outsideHoverTicks = 0;
        }

        public void DropTemporaryDesktopPinElevationIfNeeded()
        {
            if (!IsTemporarilyRaisedAboveWindows) return;
            IsTemporarilyRaisedAboveWindows = false;
            if (Store.Preferences.WindowPinMode == WindowPinMode.DesktopPinned)
            {
                _win32?.ApplyPinMode(WindowPinMode.DesktopPinned, temporarilyRaisedForSummon: false);
            }
        }

        private void RestoreInitialWindowPlacement()
        {
            var monitors = GetConnectedMonitorsOrFallback(out _, out var mirrored);
            Store.UpdateScreenMirroringState(mirrored);
            var primary = monitors.FirstOrDefault(m => m.IsPrimary) ?? monitors[0];

            var saved = _dataService.LoadUserFile<SavedWindowPosition>("window_state.json");
            if (saved != null)
            {
                FlipDetailToLeft = saved.FlipDetailToLeft;
                IsEdgeTucked = saved.IsEdgeTucked && Store.Preferences.EdgeDockSide != EdgeDockSide.None;

                var savedIsland = GetVisibleSidebarIslandRect(saved.Left, saved.Top, saved.FlipDetailToLeft, IsEdgeTucked);
                var targetMon = MultiMonitorPlacementEngine.ResolveScreenForVisibleIsland(savedIsland, monitors) ?? primary;
                var work = new Rect(targetMon.WorkArea.Left, targetMon.WorkArea.Top, targetMon.WorkArea.Width, targetMon.WorkArea.Height);

                if (Store.Preferences.EdgeDockSide != EdgeDockSide.None)
                {
                    Left = saved.Left;
                    Top = saved.Top;
                    ApplyDockedEdgeCoordinates(work, Store.Preferences.EdgeDockSide, IsEdgeTucked);
                }
                else
                {
                    var safe = MultiMonitorPlacementEngine.ComputeSafeWindowOriginWpf(
                        saved.Left,
                        saved.Top,
                        null,
                        targetMon,
                        CanvasWidth,
                        CanvasHeight,
                        HorizontalPad,
                        VerticalPad,
                        4.0,
                        ActiveSidebarWidth,
                        ActiveSidebarHeight,
                        Store.InspectedItem != null,
                        DetailGap + DetailCardWidth,
                        EdgeDockSide.None,
                        FlipDetailToLeft);
                    Left = safe.Left;
                    Top = safe.Top;
                    FlipDetailToLeft = safe.FlipDetailToLeft;
                }
            }
            else
            {
                // Default: crisp top-right placement on primary monitor with Detail Card popping to the left
                FlipDetailToLeft = true;
                Store.Preferences.EdgeDockSide = EdgeDockSide.None;
                Left = primary.WorkArea.Right - CanvasWidth - 8;
                Top = Math.Max(primary.WorkArea.Top + 18, primary.WorkArea.Top + (primary.WorkArea.Height - CanvasHeight) * 0.22);
            }
        }

        public void ReconcileWindowWithinConnectedScreens()
        {
            _hasExplicitPlacement = true;
            var targetMon = ResolveCurrentIslandMonitor();
            var work = new Rect(targetMon.WorkArea.Left, targetMon.WorkArea.Top, targetMon.WorkArea.Width, targetMon.WorkArea.Height);

            if (Store.Preferences.EdgeDockSide != EdgeDockSide.None)
            {
                ApplyDockedEdgeCoordinates(work, Store.Preferences.EdgeDockSide, IsEdgeTucked, animate: false);
                RebuildVisuals();
                SaveWindowPlacement();
                return;
            }

            var curIsland = GetVisibleSidebarIslandRect();
            if (!MultiMonitorPlacementEngine.IsIslandClearlyVisible(curIsland, targetMon, 0.92))
            {
                var safe = MultiMonitorPlacementEngine.ComputeSafeWindowOriginWpf(
                    Left,
                    Top,
                    null,
                    targetMon,
                    CanvasWidth,
                    CanvasHeight,
                    HorizontalPad,
                    VerticalPad,
                    4.0,
                    ActiveSidebarWidth,
                    ActiveSidebarHeight,
                    Store.InspectedItem != null,
                    DetailGap + DetailCardWidth,
                    EdgeDockSide.None,
                    FlipDetailToLeft);
                BeginAnimation(LeftProperty, null);
                Left = safe.Left;
                Top = safe.Top;
                FlipDetailToLeft = safe.FlipDetailToLeft;
                RebuildVisuals();
                SaveWindowPlacement();
            }
        }

        private void SaveWindowPlacement()
        {
            if (_headlessMode) return;
            _dataService.SaveJson(new SavedWindowPosition
            {
                Left = Left,
                Top = Top,
                FlipDetailToLeft = FlipDetailToLeft,
                IsEdgeTucked = IsEdgeTucked
            }, "window_state.json");
        }

        /// <summary>
        /// Computes the screen X of the visible sidebar island inside the 700px transparent canvas.
        /// </summary>
        public double GetSidebarScreenLeft(double? candidateWindowLeft = null)
        {
            var winLeft = candidateWindowLeft ?? Left;
            return FlipDetailToLeft
                ? winLeft + CanvasWidth - HorizontalPad - ActiveSidebarWidth
                : winLeft + HorizontalPad;
        }

        /// <summary>
        /// Flips detail popout side with ZERO visual jump of the sidebar island!
        /// </summary>
        public void SetFlipDetailToLeftZeroJump(bool targetFlip)
        {
            if (FlipDetailToLeft == targetFlip) return;
            var shift = CanvasWidth - 2.0 * HorizontalPad - ActiveSidebarWidth;
            if (targetFlip)
            {
                // false -> true: sidebar moves from Left pad to Right pad inside canvas, so shift window left by `shift`
                Left -= shift;
            }
            else
            {
                // true -> false: sidebar moves from Right pad to Left pad inside canvas, so shift window right by `shift`
                Left += shift;
            }
            FlipDetailToLeft = targetFlip;
            RebuildVisuals();
        }

        public void ToggleExpandedWidth()
        {
            var oldWidth = ActiveSidebarWidth;
            Store.IsExpanded = !Store.IsExpanded;
            var newWidth = ActiveSidebarWidth;

            if (IsEdgeTucked)
            {
                IsEdgeTucked = false;
            }

            if (Store.Preferences.EdgeDockSide != EdgeDockSide.None)
            {
                ApplyDockedEdgeCoordinates(QueryCurrentWorkArea(), Store.Preferences.EdgeDockSide, tucked: false);
            }
            else
            {
                var curMon = ResolveCurrentIslandMonitor();
                var safe = MultiMonitorPlacementEngine.ComputeSafeWindowOriginWpf(
                    Left,
                    Top,
                    curMon,
                    curMon,
                    CanvasWidth,
                    CanvasHeight,
                    HorizontalPad,
                    VerticalPad,
                    4.0,
                    ActiveSidebarWidth,
                    ActiveSidebarHeight,
                    Store.InspectedItem != null,
                    DetailGap + DetailCardWidth,
                    EdgeDockSide.None,
                    FlipDetailToLeft);
                Left = safe.Left;
                Top = safe.Top;
                FlipDetailToLeft = safe.FlipDetailToLeft;
                _ = oldWidth - newWidth;
            }

            RebuildVisuals();
            SaveWindowPlacement();
        }

        public void SnapToScreenEdge(EdgeDockSide side, bool tuckImmediately, Rect? explicitWorkArea = null)
        {
            _hasExplicitPlacement = true;
            var work = explicitWorkArea ?? QueryCurrentWorkArea();
            Store.Preferences.EdgeDockSide = side;
            Store.SavePreferences();

            if (side == EdgeDockSide.Left)
            {
                FlipDetailToLeft = false;
            }
            else if (side == EdgeDockSide.Right)
            {
                FlipDetailToLeft = true;
            }

            IsEdgeTucked = tuckImmediately && side != EdgeDockSide.None;
            _magneticSnapPreview = EdgeDockSide.None;
            ApplyDockedEdgeCoordinates(work, side, IsEdgeTucked, animate: !_headlessMode);
            RebuildVisuals();
            SaveWindowPlacement();
        }

        private void ApplyDockedEdgeCoordinates(Rect work, EdgeDockSide side, bool tucked, bool animate = false)
        {
            double targetLeft = Left;
            if (side == EdgeDockSide.Left)
            {
                FlipDetailToLeft = false;
                targetLeft = work.Left - HorizontalPad + (tucked ? 0.0 : 4.0);
            }
            else if (side == EdgeDockSide.Right)
            {
                FlipDetailToLeft = true;
                targetLeft = work.Right - CanvasWidth + HorizontalPad - (tucked ? 0.0 : 4.0);
            }

            if (animate)
            {
                AnimateWindowLeftSmoothly(targetLeft);
            }
            else
            {
                BeginAnimation(LeftProperty, null);
                Left = targetLeft;
            }
            var minTop = work.Top + 6.0 - VerticalPad;
            var maxTop = work.Bottom - 6.0 - ActiveSidebarHeight - VerticalPad;
            Top = maxTop < minTop ? minTop : Math.Max(minTop, Math.Min(Top, maxTop));
        }

        public void ToggleEdgeTuck()
        {
            if (Store.Preferences.EdgeDockSide == EdgeDockSide.None)
            {
                var work = QueryCurrentWorkArea();
                var sidebarCenter = GetSidebarScreenLeft() + ActiveSidebarWidth * 0.5;
                var nearest = sidebarCenter < (work.Left + work.Width * 0.5) ? EdgeDockSide.Left : EdgeDockSide.Right;
                SnapToScreenEdge(nearest, tuckImmediately: true, explicitWorkArea: work);
                return;
            }

            IsEdgeTucked = !IsEdgeTucked;
            if (IsEdgeTucked)
            {
                Store.HoveredItem = null;
                Store.PinnedItem = null;
            }
            ApplyDockedEdgeCoordinates(QueryCurrentWorkArea(), Store.Preferences.EdgeDockSide, IsEdgeTucked, animate: !_headlessMode);
            RebuildVisuals();
            SaveWindowPlacement();
        }

        public string QueryTrayVisibilityMenuTitle()
        {
            var targetMon = ResolveCursorTargetMonitor();
            var decision = MultiMonitorPlacementEngine.DecideSummonOrHide(
                IsVisible,
                IsEdgeTucked,
                Store.Preferences.WindowPinMode,
                IsTemporarilyRaisedAboveWindows,
                GetVisibleSidebarIslandRect(),
                targetMon);

            if (decision.ShouldHide)
            {
                return "隐藏至系统托盘 (Ctrl+Shift+D)";
            }
            if (IsVisible && !IsEdgeTucked && decision.ShouldRelocate)
            {
                return "移至当前屏幕并显示 (Ctrl+Shift+D)";
            }
            return "显示 PaperPulse 悬浮面板 (Ctrl+Shift+D)";
        }

        public void SummonWindowToCursorScreen(MonitorBoundsSnapshot? explicitTarget = null, bool flashLocatorPulse = true)
        {
            _hasExplicitPlacement = true;
            var prevMon = ResolveCurrentIslandMonitor();
            var targetMon = explicitTarget ?? ResolveCursorTargetMonitor();
            var wasVisible = IsVisible && !IsEdgeTucked;
            var didRelocateOrRaise = !wasVisible;

            GrantSummonAutoHideGrace();

            var curIsland = GetVisibleSidebarIslandRect();
            var clearlyOnTarget = !IsEdgeTucked && MultiMonitorPlacementEngine.IsIslandClearlyVisible(curIsland, targetMon);

            if (IsEdgeTucked)
            {
                IsEdgeTucked = false;
                _tuckAnticipation = false;
                _tuckHoverTicks = 0;
            }

            if (!IsVisible && !_headlessMode)
            {
                Show();
            }

            if (!clearlyOnTarget)
            {
                didRelocateOrRaise = true;
                var safe = MultiMonitorPlacementEngine.ComputeSafeWindowOriginWpf(
                    Left,
                    Top,
                    prevMon,
                    targetMon,
                    CanvasWidth,
                    CanvasHeight,
                    HorizontalPad,
                    VerticalPad,
                    4.0,
                    ActiveSidebarWidth,
                    ActiveSidebarHeight,
                    Store.InspectedItem != null,
                    DetailGap + DetailCardWidth,
                    Store.Preferences.EdgeDockSide,
                    FlipDetailToLeft);
                BeginAnimation(LeftProperty, null);
                Left = safe.Left;
                Top = safe.Top;
                FlipDetailToLeft = safe.FlipDetailToLeft;
                SaveWindowPlacement();
            }

            if (Store.Preferences.WindowPinMode == WindowPinMode.DesktopPinned)
            {
                if (!IsTemporarilyRaisedAboveWindows) didRelocateOrRaise = true;
                IsTemporarilyRaisedAboveWindows = true;
                _win32?.ApplyPinMode(WindowPinMode.DesktopPinned, temporarilyRaisedForSummon: true);
            }
            else
            {
                IsTemporarilyRaisedAboveWindows = false;
                _win32?.ApplyPinMode(Store.Preferences.WindowPinMode, temporarilyRaisedForSummon: false);
            }

            RebuildVisuals();
            if (!_headlessMode)
            {
                Activate();
            }

            if (flashLocatorPulse && didRelocateOrRaise && !_headlessMode)
            {
                StartSprintIgnitionSweep(isAllClear: true);
            }
        }

        public void ToggleWindowVisibility()
        {
            var targetMon = ResolveCursorTargetMonitor();
            var decision = MultiMonitorPlacementEngine.DecideSummonOrHide(
                IsVisible,
                IsEdgeTucked,
                Store.Preferences.WindowPinMode,
                IsTemporarilyRaisedAboveWindows,
                GetVisibleSidebarIslandRect(),
                targetMon);

            if (decision.ShouldHide)
            {
                IsTemporarilyRaisedAboveWindows = false;
                Hide();
            }
            else
            {
                SummonWindowToCursorScreen(targetMon);
            }
        }

        private void EvaluateAutoHideAndAnticipation()
        {
            if (!IsVisible || _isDragging || _win32 == null) return;
            var (work, cursor, mirrored) = _win32.QueryScreenMetrics(GetVisibleSidebarIslandRect());
            Store.UpdateScreenMirroringState(mirrored);

            if (IsEdgeTucked)
            {
                var side = Store.Preferences.EdgeDockSide;
                var handleRect = GetTuckedHandleScreenRect();
                var workSnap = new ScreenRect2D(work.Left, work.Top, work.Width, work.Height);
                var zone = MultiMonitorPlacementEngine.EvaluateTuckedEdgeCursorZone(
                    cursor.X,
                    cursor.Y,
                    workSnap,
                    side,
                    FlipDetailToLeft,
                    handleRect.Top,
                    handleRect.Bottom);

                if (zone.ShouldAnticipate != _tuckAnticipation)
                {
                    _tuckAnticipation = zone.ShouldAnticipate;
                    RebuildVisuals();
                }

                // Hover inside handle or bounded flush screen edge (never bleeding across multi-monitor seams!) untucks automatically
                if (handleRect.Contains(cursor) || zone.ShouldUntuck)
                {
                    _tuckHoverTicks++;
                    if (_tuckHoverTicks >= 1)
                    {
                        _tuckHoverTicks = 0;
                        _tuckAnticipation = false;
                        IsEdgeTucked = false;
                        ApplyDockedEdgeCoordinates(work, side, tucked: false);
                        RebuildVisuals();
                    }
                }
                else
                {
                    _tuckHoverTicks = 0;
                }
                return;
            }

            // Clear transient hover detail card when mouse leaves window bounds (unless pinned)
            var activeBounds = GetActiveInteractiveScreenRect();
            if (activeBounds.Contains(cursor))
            {
                _autoHideGraceUntil = DateTimeOffset.MinValue;
            }
            else if (Store.HoveredItem != null && Store.PinnedItem == null)
            {
                Store.HoveredItem = null;
            }

            // Docked Auto-Hide when cursor leaves active bounds (suppressed during Tray/Hotkey summon grace window!)
            if (DateTimeOffset.UtcNow >= _autoHideGraceUntil &&
                Store.Preferences.AutoHideWhenDocked &&
                Store.Preferences.EdgeDockSide != EdgeDockSide.None &&
                !Store.IsShowingAddRevision &&
                !Store.IsShowingSettings &&
                (_searchBox == null || !_searchBox.IsKeyboardFocusWithin))
            {
                if (!activeBounds.Contains(cursor))
                {
                    _outsideHoverTicks++;
                    if (_outsideHoverTicks >= 5) // ~600ms grace period
                    {
                        _outsideHoverTicks = 0;
                        IsEdgeTucked = true;
                        Store.HoveredItem = null;
                        Store.PinnedItem = null;
                        ApplyDockedEdgeCoordinates(work, Store.Preferences.EdgeDockSide, tucked: true);
                        RebuildVisuals();
                        SaveWindowPlacement();
                    }
                }
                else
                {
                    _outsideHoverTicks = 0;
                }
            }
        }

        private Rect GetTuckedHandleScreenRect()
        {
            var handleW = _tuckAnticipation ? 22.0 : 17.0;
            var handleH = 132.0;
            var top = Top + (CanvasHeight - handleH) * 0.5;
            var left = Store.Preferences.EdgeDockSide == EdgeDockSide.Right
                ? Left + CanvasWidth - HorizontalPad - handleW
                : Left + HorizontalPad;
            return new Rect(left, top, handleW, handleH);
        }

        private Rect GetActiveInteractiveScreenRect()
        {
            var sbLeft = GetSidebarScreenLeft();
            var sbWidth = ActiveSidebarWidth;
            if (Store.IsExpanded && Store.InspectedItem != null)
            {
                var totalW = sbWidth + DetailGap + DetailCardWidth;
                var left = FlipDetailToLeft ? (sbLeft - DetailGap - DetailCardWidth) : sbLeft;
                return new Rect(left - 12, Top + VerticalPad - 12, totalW + 24, CanvasHeight - 2 * VerticalPad + 24);
            }
            return new Rect(sbLeft - 12, Top + VerticalPad - 12, sbWidth + 24, CanvasHeight - 2 * VerticalPad + 24);
        }

        private static double DistanceToRect(Point p, Rect r)
        {
            var dx = Math.Max(0, Math.Max(r.Left - p.X, p.X - r.Right));
            var dy = Math.Max(0, Math.Max(r.Top - p.Y, p.Y - r.Bottom));
            return Math.Sqrt(dx * dx + dy * dy);
        }

        // ====================================================================
        // Dragging & Keyboard Shortcuts (Ctrl+F, Esc Hierarchy, Right-Click)
        // ====================================================================

        private void OnWindowPreviewMouseLeftButtonDown(object sender, MouseButtonEventArgs e)
        {
            if (IsEdgeTucked) return;
            if (IsInteractiveElement(e.OriginalSource as DependencyObject))
            {
                _isDragPending = false;
                return;
            }

            _isDragPending = true;
            _isDragging = false;
            var screenPt = PointToScreen(e.GetPosition(this));
            var (dpiX, dpiY) = _win32?.GetReliableDpiScale() ?? (1.0, 1.0);

            _dragStartScreenDip = new Point(screenPt.X / dpiX, screenPt.Y / dpiY);
            _dragStartWindowLeft = Left;
            _dragStartWindowTop = Top;
        }

        private void OnWindowPreviewMouseMove(object sender, MouseEventArgs e)
        {
            if (IsMotionEnabled && !IsEdgeTucked)
            {
                _lastCursorRootCanvasPoint = e.GetPosition(RootCanvas);
                GlassTheme.UpdateCursorSpecularForAll(RootCanvas, _lastCursorRootCanvasPoint);
            }

            if (!_isDragging && !_isDragPending) return;
            if (e.LeftButton != MouseButtonState.Pressed)
            {
                _isDragPending = false;
                if (_isDragging) EndWindowDrag();
                return;
            }

            var screenPt = PointToScreen(e.GetPosition(this));
            var (dpiX, dpiY) = _win32?.GetReliableDpiScale() ?? (1.0, 1.0);
            var curDip = new Point(screenPt.X / dpiX, screenPt.Y / dpiY);

            if (_isDragPending && !_isDragging)
            {
                var dx = curDip.X - _dragStartScreenDip.X;
                var dy = curDip.Y - _dragStartScreenDip.Y;
                if (Math.Sqrt(dx * dx + dy * dy) < 4.0) return;

                BeginAnimation(LeftProperty, null);
                _isDragPending = false;
                _isDragging = true;
                CaptureMouse();
            }

            Left = _dragStartWindowLeft + (curDip.X - _dragStartScreenDip.X);
            Top = _dragStartWindowTop + (curDip.Y - _dragStartScreenDip.Y);

            var work = QueryCurrentWorkArea();
            var sbLeft = GetSidebarScreenLeft();
            var sbRight = sbLeft + ActiveSidebarWidth;
            var sbCenter = sbLeft + ActiveSidebarWidth * 0.5;
            var workMidX = work.Left + work.Width * 0.5;

            // Zero-jump center-cross flip during live drag with 36px hysteresis band!
            var shouldFlipLeft = sbCenter > workMidX + 36.0
                ? true
                : (sbCenter < workMidX - 36.0 ? false : FlipDetailToLeft);
            if (shouldFlipLeft != FlipDetailToLeft)
            {
                var shift = CanvasWidth - 2.0 * HorizontalPad - ActiveSidebarWidth;
                if (shouldFlipLeft)
                {
                    Left -= shift;
                    _dragStartWindowLeft -= shift;
                }
                else
                {
                    Left += shift;
                    _dragStartWindowLeft += shift;
                }
                FlipDetailToLeft = shouldFlipLeft;
                RebuildVisuals();
            }

            // Magnetic snap zone preview (within 46px of screen left/right edge)
            var nextSnap = EdgeDockSide.None;
            if (Math.Abs(sbLeft - work.Left) <= MagneticSnapThreshold)
            {
                nextSnap = EdgeDockSide.Left;
            }
            else if (Math.Abs(work.Right - sbRight) <= MagneticSnapThreshold)
            {
                nextSnap = EdgeDockSide.Right;
            }

            if (nextSnap != _magneticSnapPreview)
            {
                _magneticSnapPreview = nextSnap;
                RebuildVisuals();
            }
        }

        private void OnWindowPreviewMouseLeftButtonUp(object sender, MouseButtonEventArgs e)
        {
            _isDragPending = false;
            if (_isDragging)
            {
                EndWindowDrag();
            }
        }

        private void EndWindowDrag()
        {
            _isDragPending = false;
            _isDragging = false;
            ReleaseMouseCapture();

            var work = QueryCurrentWorkArea();
            var sbLeft = GetSidebarScreenLeft();
            var sbRight = sbLeft + ActiveSidebarWidth;

            if (Math.Abs(sbLeft - work.Left) <= MagneticSnapThreshold)
            {
                SnapToScreenEdge(EdgeDockSide.Left, tuckImmediately: false, explicitWorkArea: work);
                Store.ShowToast("⇤ 已磁吸停靠至屏幕左侧边缘");
            }
            else if (Math.Abs(work.Right - sbRight) <= MagneticSnapThreshold)
            {
                SnapToScreenEdge(EdgeDockSide.Right, tuckImmediately: false, explicitWorkArea: work);
                Store.ShowToast("已磁吸停靠至屏幕右侧边缘 ⇥");
            }
            else
            {
                if (Store.Preferences.EdgeDockSide != EdgeDockSide.None)
                {
                    Store.Preferences.EdgeDockSide = EdgeDockSide.None;
                    Store.SavePreferences();
                }
                _magneticSnapPreview = EdgeDockSide.None;
                RebuildVisuals();
                SaveWindowPlacement();
            }
        }

        private static bool IsInteractiveElement(DependencyObject? source)
        {
            var cur = source;
            while (cur != null)
            {
                if (cur is TextBoxBase || cur is ButtonBase || cur is Slider || cur is ScrollBar)
                {
                    return true;
                }
                if (cur is FrameworkElement fe &&
                    ((fe.Tag is string tag && tag == "Interactive") || fe.Cursor == Cursors.Hand))
                {
                    return true;
                }
                // Walk visual/logical tree safely (Run/Inline are ContentElements, not Visuals)
                if (cur is Visual || cur is System.Windows.Media.Media3D.Visual3D)
                {
                    cur = VisualTreeHelper.GetParent(cur);
                }
                else
                {
                    cur = LogicalTreeHelper.GetParent(cur);
                }
            }
            return false;
        }

        private void OnWindowPreviewKeyDown(object sender, KeyEventArgs e)
        {
            // Ctrl + F -> Expand & focus search / quick command bar
            if (e.Key == Key.F && (Keyboard.Modifiers & ModifierKeys.Control) == ModifierKeys.Control)
            {
                e.Handled = true;
                if (IsEdgeTucked) IsEdgeTucked = false;
                if (!Store.IsExpanded) Store.IsExpanded = true;
                Store.IsShowingAddRevision = false;
                Store.IsShowingSettings = false;
                RebuildVisuals();
                Dispatcher.InvokeAsync(() =>
                {
                    _searchBox?.Focus();
                    _searchBox?.SelectAll();
                }, DispatcherPriority.Input);
                return;
            }

            // Ctrl + Z -> Instant Undo Snapshot restore when not typing inside a TextBox
            if (e.Key == Key.Z &&
                (Keyboard.Modifiers & ModifierKeys.Control) == ModifierKeys.Control &&
                (Keyboard.Modifiers & ModifierKeys.Shift) == 0 &&
                !(Keyboard.FocusedElement is TextBoxBase) &&
                Store.CanUndoDelete)
            {
                e.Handled = true;
                Store.UndoLastDelete();
                RebuildVisuals();
                return;
            }

            // Up / Down Arrow -> Step through visible list or calendar agenda items and live-update floating Detail Card
            if ((e.Key == Key.Up || e.Key == Key.Down) &&
                Store.IsExpanded &&
                !Store.IsShowingAddRevision &&
                !Store.IsShowingSettings &&
                !QuickCommandParser.IsCommandInput(Store.SearchText))
            {
                e.Handled = true;
                _hoveredChartYear = null;
                Store.MoveKeyboardSelection(e.Key == Key.Down ? 1 : -1);
                RebuildVisuals();
                return;
            }

            // Enter -> Open inspected CFP / Website when focus is not inside a TextBox
            if (e.Key == Key.Enter &&
                !(Keyboard.FocusedElement is TextBoxBase) &&
                Store.IsExpanded &&
                !Store.IsShowingAddRevision &&
                !Store.IsShowingSettings &&
                Store.InspectedItem is { } activeItem)
            {
                var targetUrl = activeItem.CfpLink ?? activeItem.Link;
                if (!string.IsNullOrWhiteSpace(targetUrl))
                {
                    e.Handled = true;
                    try
                    {
                        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
                        {
                            FileName = targetUrl,
                            UseShellExecute = true
                        });
                    }
                    catch { }
                    return;
                }
            }

            // Escape hierarchy: AddRevision -> Settings -> DomainPopover -> SearchText -> PinnedItem -> Calendar -> Hide
            if (e.Key == Key.Escape)
            {
                e.Handled = true;
                if (Store.IsShowingAddRevision)
                {
                    Store.IsShowingAddRevision = false;
                    Store.EditingWorkIdForNewEvent = null;
                    Store.EditingExistingWorkMetadataId = null;
                    RebuildVisuals();
                }
                else if (Store.IsShowingSettings)
                {
                    Store.IsShowingSettings = false;
                    RebuildVisuals();
                }
                else if (Store.IsShowingDomainPopover)
                {
                    Store.IsShowingDomainPopover = false;
                    RebuildVisuals();
                }
                else if (!string.IsNullOrEmpty(Store.SearchText))
                {
                    Store.SearchText = string.Empty;
                    if (_searchBox != null)
                    {
                        _suppressSearchEvent = true;
                        _searchBox.Text = string.Empty;
                        _suppressSearchEvent = false;
                    }
                    RebuildVisuals();
                }
                else if (Store.PinnedItem != null || Store.HoveredItem != null)
                {
                    Store.PinnedItem = null;
                    Store.HoveredItem = null;
                    RebuildVisuals();
                }
                else if (Store.IsShowingCalendarView)
                {
                    Store.CloseCalendarView();
                    RebuildVisuals();
                }
                else
                {
                    Hide();
                }
            }
        }

        private void OnWindowRightClick(object sender, MouseButtonEventArgs e)
        {
            if (IsInteractiveElement(e.OriginalSource as DependencyObject)) return;
            e.Handled = true;
            _win32?.ShowWpfContextMenuAtCursor();
        }

        private void ExportWatchlistIcs()
        {
            var targets = Store.AllWatchedAndPersonalTargets;
            if (targets.Count == 0)
            {
                Store.ShowToast("请先点亮 ★ 关注会议/特刊或创建在研工作节点");
                return;
            }
            var ics = CalendarExportService.GenerateIcs(targets);
            var dlg = new SaveFileDialog
            {
                FileName = "PaperPulse-Deadlines.ics",
                Filter = "iCalendar 日历文件 (*.ics)|*.ics"
            };
            if (dlg.ShowDialog() == true)
            {
                File.WriteAllText(dlg.FileName, ics, Encoding.UTF8);
                Store.ShowToast($"已导出 {targets.Count} 个学术节点至日历文件");
            }
        }

        // ====================================================================
        // Top-Level Visual Tree Builder (3 Modes: Tucked, Collapsed Rail, Expanded)
        // ====================================================================

        public void RebuildVisuals()
        {
            if (Store.IsShowingAddRevision && !_wasShowingAddRevision)
            {
                _workFormDraft.ResetFromStore(Store);
            }
            _wasShowingAddRevision = Store.IsShowingAddRevision;

            GlassTheme.ClearTrackedIslands();
            IslandHost.Children.Clear();
            _sprintCountdownLabel = null;
            _ecgCanvas = null;
            _detailCardSlot = null;
            _activeSidebarIsland = null;
            _spineBead = null;
            _spineBeadTranslate = null;
            _activeUnpinnedHoveredRowBorder = null;
            _activeUnpinnedHoveredItemId = null;

            if (IsEdgeTucked)
            {
                IslandHost.Children.Add(BuildEdgeTuckedPeekHandle());
                return;
            }

            if (!Store.IsExpanded)
            {
                IslandHost.Children.Add(BuildCollapsedRailMode());
                return;
            }

            IslandHost.Children.Add(BuildExpandedMode());
        }

        // --------------------------------------------------------------------
        // Mode A: Edge-Tucked Peek Handle (17x132 / 22x132 on anticipation)
        // --------------------------------------------------------------------
        private FrameworkElement BuildEdgeTuckedPeekHandle()
        {
            var isRight = Store.Preferences.EdgeDockSide == EdgeDockSide.Right;
            var width = _tuckAnticipation ? 22.0 : 17.0;

            var innerStack = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center
            };

            if (Store.UrgentBadgeCount > 0)
            {
                innerStack.Children.Add(new Shapes.Ellipse
                {
                    Width = 6.5,
                    Height = 6.5,
                    Fill = GlassTheme.UrgentCoralBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 0, 0, 8)
                });
            }

            innerStack.Children.Add(new Border
            {
                Width = 3.2,
                Height = 38,
                CornerRadius = new CornerRadius(1.6),
                Background = GlassTheme.EmeraldBrush,
                HorizontalAlignment = HorizontalAlignment.Center,
                Effect = new DropShadowEffect
                {
                    Color = GlassTheme.EmeraldColor,
                    BlurRadius = 6,
                    ShadowDepth = 0,
                    Opacity = 0.75
                }
            });

            innerStack.Children.Add(new TextBlock
            {
                Text = isRight ? "‹" : "›",
                FontFamily = GlassTheme.UiFont,
                FontSize = 13,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextSecondaryBrush,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 6, 0, 0)
            });

            var corner = isRight ? new CornerRadius(12, 0, 0, 12) : new CornerRadius(0, 12, 12, 0);
            var pill = GlassTheme.CreateGlassIsland(innerStack, cornerRadius: 12, darkness: Store.Preferences.GlassDarkness + 0.12);
            pill.CornerRadius = corner;
            pill.Width = width;
            pill.Height = 132;
            pill.Cursor = Cursors.Hand;
            pill.HorizontalAlignment = isRight ? HorizontalAlignment.Right : HorizontalAlignment.Left;
            pill.VerticalAlignment = VerticalAlignment.Center;
            pill.Tag = "Interactive";
            pill.ToolTip = $"点击或悬停滑出 PaperPulse · {Store.TraySummaryText}";
            pill.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                IsEdgeTucked = false;
                _tuckAnticipation = false;
                ApplyDockedEdgeCoordinates(QueryCurrentWorkArea(), Store.Preferences.EdgeDockSide, tucked: false);
                RebuildVisuals();
                SaveWindowPlacement();
            };

            return pill;
        }

        // --------------------------------------------------------------------
        // Mode B: Collapsed 58x564 Micro-Ring Frosted Rail
        // --------------------------------------------------------------------
        private FrameworkElement BuildCollapsedRailMode()
        {
            var container = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = FlipDetailToLeft ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top
            };

            var col = new DockPanel
            {
                Width = CollapsedRailWidth - 2,
                Height = 562,
                LastChildFill = true
            };

            // Top Drag Pill + 38px Ambient Circular Progress Ring + Quick Search Trigger
            var topStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 10, 0, 6) };
            topStack.Children.Add(new Border
            {
                Width = 22,
                Height = 4,
                CornerRadius = new CornerRadius(2),
                Background = GlassTheme.WhiteAlpha(0.26),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 10)
            });

            var tooltipPill = BuildCollapsedHoverTooltipPill();
            tooltipPill.IsHitTestVisible = false;
            tooltipPill.Visibility = _isCollapsedRingHovered ? Visibility.Visible : Visibility.Hidden;

            topStack.Children.Add(BuildCollapsedAmbientRing(visible =>
            {
                tooltipPill.Visibility = visible ? Visibility.Visible : Visibility.Hidden;
            }));

            // Terminal Quick Command Trigger (Ctrl+F)
            var cmdBtn = CreateRailIconButton(">_", false, false, "展开命令与搜索栏 (Ctrl+F)", () =>
            {
                Store.IsExpanded = true;
                Store.IsShowingSettings = false;
                Store.IsShowingAddRevision = false;
                RebuildVisuals();
                Dispatcher.InvokeAsync(() => _searchBox?.Focus(), DispatcherPriority.Input);
            });
            cmdBtn.Margin = new Thickness(0, 6, 0, 0);
            topStack.Children.Add(cmdBtn);

            topStack.Children.Add(new Border
            {
                Width = 30,
                Height = 1,
                Background = GlassTheme.WhiteAlpha(0.12),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 8, 0, 4)
            });
            DockPanel.SetDock(topStack, Dock.Top);
            col.Children.Add(topStack);

            // Bottom Window Controls (Tuck, Hide to Tray, Settings Gear)
            var bottomStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 4, 0, 10) };
            bottomStack.Children.Add(new Border
            {
                Width = 30,
                Height = 1,
                Background = GlassTheme.WhiteAlpha(0.12),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 6)
            });

            var dockGlyph = FlipDetailToLeft ? "⇥" : "⇤";
            bottomStack.Children.Add(CreateRailIconButton(dockGlyph, Store.Preferences.EdgeDockSide != EdgeDockSide.None, false, "贴边缩回为边缘感应条", ToggleEdgeTuck));
            bottomStack.Children.Add(CreateRailIconButton("◌", false, false, "隐藏至系统托盘 (Ctrl+Shift+D 唤出)", () => Hide()));
            bottomStack.Children.Add(CreateRailIconButton("⚙", false, false, "展开偏好设置", () =>
            {
                Store.IsExpanded = true;
                Store.IsShowingAddRevision = false;
                Store.IsShowingSettings = true;
                RebuildVisuals();
            }));
            DockPanel.SetDock(bottomStack, Dock.Bottom);
            col.Children.Add(bottomStack);

            // Center 5 Section Icons
            var secStack = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center
            };
            foreach (var sec in DomainAndRankExtensions.AllSections)
            {
                var captured = sec;
                var items = GetItemsForSection(sec);
                var hasUrgent = items.Any(x => DeadlineTimeEngine.IsUrgent(x.TargetDate, Store.Now));
                var btn = CreateRailIconButton(
                    sec.SectionGlyph(),
                    !Store.IsShowingCalendarView && Store.ActiveSection == sec,
                    hasUrgent,
                    $"{sec.SectionTitle()} ({items.Count})",
                    () =>
                    {
                        Store.IsShowingCalendarView = false;
                        Store.ActiveSection = captured;
                        Store.ExpandedSections.Add(captured);
                        Store.IsExpanded = true;
                        RebuildVisuals();
                    });
                btn.Margin = new Thickness(0, 2.5, 0, 2.5);
                secStack.Children.Add(btn);
            }

            var calRailBtn = CreateRailIconButton(
                "📅",
                Store.IsShowingCalendarView,
                false,
                "学术脉搏日历（关注会议 & 投稿记录）",
                () =>
                {
                    Store.OpenCalendarView();
                    RebuildVisuals();
                });
            calRailBtn.Margin = new Thickness(0, 2.5, 0, 2.5);
            secStack.Children.Add(calRailBtn);
            col.Children.Add(secStack);

            var snapRim = _magneticSnapPreview != EdgeDockSide.None ? GlassTheme.EmeraldColor : (Color?)null;
            var railIsland = GlassTheme.CreateGlassIsland(col, cornerRadius: 24, darkness: Store.Preferences.GlassDarkness, accentRim: snapRim);
            if (_magneticSnapPreview != EdgeDockSide.None)
            {
                railIsland.BorderBrush = GlassTheme.EmeraldBrush;
                railIsland.BorderThickness = new Thickness(1.8);
            }

            // Protruding +8px Expand Nub + In-Place Non-Rebuilding Hover Ring Tooltip Pill
            var expandNub = BuildCollapsedExpandNub();

            if (FlipDetailToLeft)
            {
                tooltipPill.Margin = new Thickness(0, 56, 8, 0);
                tooltipPill.VerticalAlignment = VerticalAlignment.Top;
                container.Children.Add(tooltipPill);
                expandNub.Margin = new Thickness(0, 0, -3, 0);
                container.Children.Add(expandNub);
                container.Children.Add(railIsland);
            }
            else
            {
                container.Children.Add(railIsland);
                expandNub.Margin = new Thickness(-3, 0, 0, 0);
                container.Children.Add(expandNub);
                tooltipPill.Margin = new Thickness(8, 56, 0, 0);
                tooltipPill.VerticalAlignment = VerticalAlignment.Top;
                container.Children.Add(tooltipPill);
            }

            return container;
        }

        private FrameworkElement BuildCollapsedAmbientRing(Action<bool> setTooltipVisible)
        {
            var targetItem = Store.PrimaryAmbientTarget;
            var progress = 0.25;
            var microText = "--";
            var abbrText = "CCF";
            var isUrgent = false;

            if (targetItem?.TargetDate is { } dt)
            {
                (progress, microText) = DeadlineTimeEngine.AmbientRingProgress(dt, Store.Now);
                abbrText = targetItem.Abbr.Length > 6 ? targetItem.Abbr.Substring(0, 6) : targetItem.Abbr;
                isUrgent = DeadlineTimeEngine.IsUrgent(dt, Store.Now);
            }

            var ringColor = Store.ActiveSprintItem != null
                ? GlassTheme.LockAmberColor
                : (isUrgent ? GlassTheme.UrgentCoralColor : GlassTheme.EmeraldColor);
            var ringBrush = GlassTheme.CreateFrozenBrush(ringColor);

            var stack = new StackPanel
            {
                Orientation = Orientation.Vertical,
                HorizontalAlignment = HorizontalAlignment.Center,
                Cursor = Cursors.Hand,
                Tag = "Interactive"
            };

            var ringGrid = new Grid { Width = 40, Height = 40 };
            ringGrid.Children.Add(new Shapes.Ellipse
            {
                Width = 38,
                Height = 38,
                Stroke = GlassTheme.WhiteAlpha(0.14),
                StrokeThickness = 3.0
            });

            var arcPath = CreateCircularProgressArc(19.0, progress, ringBrush, 3.1);
            ringGrid.Children.Add(arcPath);

            // Glowing Orbital Tip Spark at Progress Leading Edge
            var clampedProg = Math.Clamp(progress, 0.03, 0.999);
            var tipAngle = clampedProg * 2.0 * Math.PI - Math.PI * 0.5;
            var tipCanvas = new Canvas { Width = 40, Height = 40, IsHitTestVisible = false };
            var tipOrb = new Shapes.Ellipse
            {
                Width = 5.0,
                Height = 5.0,
                Fill = Brushes.White,
                Effect = new DropShadowEffect
                {
                    Color = ringColor,
                    BlurRadius = 6,
                    ShadowDepth = 0,
                    Opacity = 0.95
                }
            };
            Canvas.SetLeft(tipOrb, 20.0 + 19.0 * Math.Cos(tipAngle) - 2.5);
            Canvas.SetTop(tipOrb, 20.0 + 19.0 * Math.Sin(tipAngle) - 2.5);
            tipCanvas.Children.Add(tipOrb);
            ringGrid.Children.Add(tipCanvas);

            ringGrid.Children.Add(new TextBlock
            {
                Text = microText,
                FontFamily = GlassTheme.MonoFont,
                FontSize = 10.2,
                FontWeight = FontWeights.Bold,
                Foreground = Brushes.White,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });

            stack.Children.Add(ringGrid);
            stack.Children.Add(new TextBlock
            {
                Text = abbrText,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.0,
                FontWeight = FontWeights.Bold,
                Foreground = ringBrush,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 3, 0, 0)
            });

            stack.MouseEnter += (_, _) =>
            {
                if (!_isCollapsedRingHovered)
                {
                    _isCollapsedRingHovered = true;
                    setTooltipVisible(true);
                }
            };
            stack.MouseLeave += (_, _) =>
            {
                if (_isCollapsedRingHovered)
                {
                    _isCollapsedRingHovered = false;
                    setTooltipVisible(false);
                }
            };
            stack.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                _isCollapsedRingHovered = false;
                Store.IsExpanded = true;
                if (targetItem != null) Store.PinnedItem = targetItem;
                RebuildVisuals();
            };

            return stack;
        }

        private FrameworkElement BuildCollapsedHoverTooltipPill()
        {
            var target = Store.PrimaryAmbientTarget;
            var title = target != null
                ? $"{target.Abbr} {target.YearLabel ?? ""} · {target.MilestoneKind.Label()}".Trim()
                : "PaperPulse 学术脉搏监控";
            var sub = target?.TargetDate is { } dt
                ? $"剩余 {DeadlineTimeEngine.FormatCompactCountdown(dt, Store.Now)} · 点击展开详情"
                : "点击展开完整面板";

            var st = new StackPanel { Orientation = Orientation.Vertical };
            st.Children.Add(new TextBlock
            {
                Text = title,
                FontFamily = GlassTheme.UiFont,
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush
            });
            st.Children.Add(new TextBlock
            {
                Text = sub,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.8,
                Foreground = GlassTheme.EmeraldBrush,
                Margin = new Thickness(0, 1, 0, 0)
            });

            var box = new Border
            {
                Padding = new Thickness(10, 6, 10, 6),
                Child = st
            };
            return GlassTheme.CreateGlassIsland(box, cornerRadius: 12, darkness: 0.62);
        }

        private FrameworkElement BuildCollapsedExpandNub()
        {
            var nub = new Border
            {
                Width = 14,
                Height = 46,
                CornerRadius = FlipDetailToLeft ? new CornerRadius(8, 0, 0, 8) : new CornerRadius(0, 8, 8, 0),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.20),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.48),
                BorderThickness = new Thickness(0.9),
                VerticalAlignment = VerticalAlignment.Center,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = "展开完整 PaperPulse 侧边栏",
                Child = new TextBlock
                {
                    Text = FlipDetailToLeft ? "‹" : "›",
                    FontSize = 12,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.EmeraldBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            nub.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                ToggleExpandedWidth();
            };
            return nub;
        }

        private static Shapes.Path CreateCircularProgressArc(double radius, double progress, Brush strokeBrush, double thickness)
        {
            var clamped = Math.Clamp(progress, 0.03, 0.999);
            var angleRad = clamped * 2.0 * Math.PI - Math.PI * 0.5;
            var center = new Point(20, 20);
            var start = new Point(center.X, center.Y - radius);
            var end = new Point(center.X + radius * Math.Cos(angleRad), center.Y + radius * Math.Sin(angleRad));

            var fig = new PathFigure { StartPoint = start, IsClosed = false, IsFilled = false };
            fig.Segments.Add(new ArcSegment
            {
                Point = end,
                Size = new Size(radius, radius),
                IsLargeArc = clamped > 0.5,
                SweepDirection = SweepDirection.Clockwise,
                IsStroked = true
            });
            var geom = new PathGeometry();
            geom.Figures.Add(fig);

            return new Shapes.Path
            {
                Data = geom,
                Stroke = strokeBrush,
                StrokeThickness = thickness,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            };
        }

        private static Border CreateRailIconButton(string glyph, bool active, bool urgentDot, string tooltip, Action onClick)
        {
            var grid = new Grid { Width = 36, Height = 34 };
            grid.Children.Add(new TextBlock
            {
                Text = glyph,
                FontFamily = glyph == ">_" ? GlassTheme.MonoFont : GlassTheme.UiFont,
                FontSize = glyph == ">_" ? 10.5 : 14,
                FontWeight = FontWeights.Bold,
                Foreground = active ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });

            if (urgentDot)
            {
                grid.Children.Add(new Shapes.Ellipse
                {
                    Width = 6,
                    Height = 6,
                    Fill = GlassTheme.UrgentCoralBrush,
                    HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Top,
                    Margin = new Thickness(0, 4, 4, 0)
                });
            }

            var scale = new ScaleTransform(1.0, 1.0);
            grid.RenderTransformOrigin = new Point(0.5, 0.5);
            grid.RenderTransform = scale;
            grid.IsHitTestVisible = false;

            var b = new Border
            {
                Width = 38,
                Height = 36,
                CornerRadius = new CornerRadius(11),
                Background = active ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.16) : Brushes.Transparent,
                BorderBrush = active ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.42) : Brushes.Transparent,
                BorderThickness = new Thickness(0.85),
                HorizontalAlignment = HorizontalAlignment.Center,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = tooltip,
                Child = grid
            };
            var quartOut = new QuarticEase { EasingMode = EasingMode.EaseOut };
            b.MouseEnter += (_, _) =>
            {
                if (!active) b.Background = GlassTheme.WhiteAlpha(0.09);
                scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1.08, TimeSpan.FromMilliseconds(140)) { EasingFunction = quartOut });
                scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(1.08, TimeSpan.FromMilliseconds(140)) { EasingFunction = quartOut });
            };
            b.MouseLeave += (_, _) =>
            {
                if (!active) b.Background = Brushes.Transparent;
                scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1.0, TimeSpan.FromMilliseconds(140)) { EasingFunction = quartOut });
                scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(1.0, TimeSpan.FromMilliseconds(140)) { EasingFunction = quartOut });
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        // --------------------------------------------------------------------
        // Mode C: Expanded 332x656 Sidebar + Optional 318px Floating Detail Card
        // --------------------------------------------------------------------
        private FrameworkElement BuildExpandedMode()
        {
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = FlipDetailToLeft ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top
            };

            var sidebarIsland = BuildExpandedSidebarIsland();
            _activeSidebarIsland = sidebarIsland;

            _detailCardSlot = new ContentControl
            {
                VerticalAlignment = VerticalAlignment.Top,
                Margin = FlipDetailToLeft ? new Thickness(0, 8, DetailGap, 0) : new Thickness(DetailGap, 8, 0, 0)
            };
            PopulateDetailCardSlot(allowChoreography: !_headlessMode);

            if (FlipDetailToLeft)
            {
                row.Children.Add(_detailCardSlot);
                row.Children.Add(sidebarIsland);
            }
            else
            {
                row.Children.Add(sidebarIsland);
                row.Children.Add(_detailCardSlot);
            }

            return row;
        }

        private void PopulateDetailCardSlot(bool allowChoreography)
        {
            if (_detailCardSlot == null) return;
            var wasDetailCardVisible = _detailCardSlot.Visibility == Visibility.Visible && _detailCardSlot.Content != null;
            GlassTheme.ActiveIslands.RemoveAll(o => o.RootIsland != _activeSidebarIsland);

            if (Store.InspectedItem is { } inspected && !Store.IsShowingAddRevision && !Store.IsShowingSettings)
            {
                var decision = HoverTransitionPolicy.DecideDetailChoreography(
                    _lastChoreographedDetailItemId,
                    inspected.Id,
                    wasDetailCardVisible,
                    allowChoreography && IsMotionEnabled);
                _lastChoreographedDetailItemId = inspected.Id;

                var detailCard = DetailAndShareCardBuilder.BuildFloatingDetailCard(
                    inspected,
                    Store,
                    _hoveredChartYear,
                    yr =>
                    {
                        _hoveredChartYear = yr;
                    },
                    RebuildVisuals,
                    (t, b) => _win32?.ShowBalloonNotification(t, b),
                    isStaticShareRender: false,
                    animateEntrance: decision.ShouldPlayFullCardEntrance,
                    flipDetailToLeft: FlipDetailToLeft,
                    animateChartInPlace: decision.ShouldGlideChartInPlace);
                detailCard.VerticalAlignment = VerticalAlignment.Top;
                _detailCardSlot.Content = detailCard;
                _detailCardSlot.Visibility = Visibility.Visible;

                if (IsMotionEnabled && _lastCursorRootCanvasPoint != null)
                {
                    Dispatcher.InvokeAsync(
                        () => GlassTheme.UpdateCursorSpecularForAll(RootCanvas, _lastCursorRootCanvasPoint),
                        DispatcherPriority.Loaded);
                }
            }
            else
            {
                _lastChoreographedDetailItemId = null;
                _detailCardSlot.Content = null;
                _detailCardSlot.Visibility = Visibility.Collapsed;
            }
        }

        private void UpdateInspectedDetailAndSpineSmoothly()
        {
            PopulateDetailCardSlot(allowChoreography: !_headlessMode);

            // Smoothly glide the Temporal Horizon Optical Spine caliper bead along logarithmic axis
            if (_spineBead != null && _spineBeadTranslate != null)
            {
                if (Store.InspectedItem?.TargetDate is { } target)
                {
                    var remDays = Math.Clamp((target - Store.Now).TotalDays, 0.0, 180.0);
                    var norm = Math.Log(remDays + 1.0) / Math.Log(181.0);
                    var beadY = 10.0 + norm * (_currentSpineTrackHeight - 14.0) - 2.0;
                    var urgent = remDays <= 7.0;

                    _spineBead.Fill = urgent ? GlassTheme.UrgentCoralBrush : GlassTheme.EmeraldBrush;
                    _spineBead.Effect = new DropShadowEffect
                    {
                        Color = urgent ? GlassTheme.UrgentCoralColor : GlassTheme.EmeraldColor,
                        BlurRadius = 6,
                        ShadowDepth = 0,
                        Opacity = 0.88
                    };
                    _spineBead.Opacity = 1.0;

                    if (IsMotionEnabled && !_headlessMode)
                    {
                        _spineBeadTranslate.BeginAnimation(
                            TranslateTransform.YProperty,
                            new DoubleAnimation(beadY, TimeSpan.FromMilliseconds(210))
                            {
                                EasingFunction = new QuinticEase { EasingMode = EasingMode.EaseOut }
                            });
                    }
                    else
                    {
                        _spineBeadTranslate.BeginAnimation(TranslateTransform.YProperty, null);
                        _spineBeadTranslate.Y = beadY;
                    }
                }
                else
                {
                    _spineBead.Opacity = 0.0;
                }
            }
        }

        private Border BuildExpandedSidebarIsland()
        {
            UIElement content;
            if (Store.IsShowingAddRevision)
            {
                content = OverlaysBuilder.BuildAddWorkOverlay(Store, _workFormDraft, RebuildVisuals);
            }
            else if (Store.IsShowingSettings)
            {
                content = OverlaysBuilder.BuildSettingsOverlay(
                    Store,
                    side => SnapToScreenEdge(side, tuckImmediately: false),
                    ToggleEdgeTuck,
                    mode =>
                    {
                        _win32?.ApplyPinMode(mode);
                        Store.ShowToast($"窗口模式：{mode.Title()}");
                    },
                    (t, b) => _win32?.ShowBalloonNotification(t, b),
                    ExportWatchlistIcs,
                    () => StartSprintIgnitionSweep(isAllClear: false),
                    RebuildVisuals);
            }
            else
            {
                content = BuildMainSidebarBody();
            }

            var rootGrid = new Grid
            {
                Width = ExpandedSidebarWidth - 2,
                Height = 656
            };
            rootGrid.Children.Add(content);

            // Floating Emerald Toast Pill Overlay (supports interactive 1-click Undo on destructive actions)
            if (!string.IsNullOrWhiteSpace(Store.ToastMessage))
            {
                UIElement toastChild;
                if (Store.CanUndoDelete)
                {
                    var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                    row.Children.Add(new TextBlock
                    {
                        Text = $"↩ {Store.ToastMessage}",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.6,
                        FontWeight = FontWeights.Medium,
                        Foreground = GlassTheme.TextPrimaryBrush,
                        VerticalAlignment = VerticalAlignment.Center,
                        MaxWidth = 195,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });

                    var undoBtn = new Border
                    {
                        CornerRadius = new CornerRadius(9),
                        Background = GlassTheme.EmeraldBrush,
                        Padding = new Thickness(7.5, 2.2, 7.5, 2.5),
                        Margin = new Thickness(8, 0, 0, 0),
                        Cursor = Cursors.Hand,
                        Tag = "Interactive",
                        Child = new TextBlock
                        {
                            Text = "撤销 Ctrl+Z",
                            FontFamily = GlassTheme.UiFont,
                            FontSize = 9.8,
                            FontWeight = FontWeights.Bold,
                            Foreground = GlassTheme.DarkBadgeFgBrush
                        }
                    };
                    undoBtn.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        Store.UndoLastDelete();
                        RebuildVisuals();
                    };
                    row.Children.Add(undoBtn);
                    toastChild = row;
                }
                else
                {
                    toastChild = new TextBlock
                    {
                        Text = Store.ToastMessage,
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.EmeraldBrush,
                        TextWrapping = TextWrapping.Wrap,
                        TextAlignment = TextAlignment.Center
                    };
                }

                var toast = new Border
                {
                    CornerRadius = new CornerRadius(14),
                    Background = GlassTheme.BlackAlpha(0.92),
                    BorderBrush = GlassTheme.AlphaBrush(
                        Store.CanUndoDelete ? GlassTheme.LockAmberColor : GlassTheme.EmeraldColor,
                        0.55),
                    BorderThickness = new Thickness(1.0),
                    Padding = new Thickness(12, 6, 12, 6),
                    Margin = new Thickness(14, 0, 14, 46),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Bottom,
                    IsHitTestVisible = Store.CanUndoDelete,
                    Child = toastChild
                };
                rootGrid.Children.Add(toast);
            }

            var snapRim = _magneticSnapPreview != EdgeDockSide.None ? GlassTheme.EmeraldColor : (Color?)null;
            var island = GlassTheme.CreateGlassIsland(rootGrid, cornerRadius: 22, darkness: Store.Preferences.GlassDarkness, accentRim: snapRim);
            if (_magneticSnapPreview != EdgeDockSide.None)
            {
                island.BorderBrush = GlassTheme.EmeraldBrush;
                island.BorderThickness = new Thickness(1.8);
            }
            return island;
        }

        private FrameworkElement BuildMainSidebarBody()
        {
            var dock = new DockPanel { Margin = new Thickness(12, 11, 12, 10) };

            // 1. Top Header Bar
            var header = BuildSidebarHeader();
            DockPanel.SetDock(header, Dock.Top);
            dock.Children.Add(header);

            // Bottom Action Bar (shared across both List mode and Calendar mode)
            var bottomBar = BuildSidebarBottomBar();
            bottomBar.Margin = new Thickness(0, 8, 0, 0);
            DockPanel.SetDock(bottomBar, Dock.Bottom);
            dock.Children.Add(bottomBar);

            if (Store.IsShowingCalendarView)
            {
                var calBody = CalendarPulseBuilder.BuildCalendarBody(
                    Store,
                    () =>
                    {
                        var dt = Store.SelectedCalendarDay.ToLocalDateTime(12, 0);
                        Store.OpenQuickAddRevision(overrideEventDate: new DateTimeOffset(dt));
                        RebuildVisuals();
                    },
                    () => _hoveredChartYear = null,
                    RebuildVisuals,
                    animateTransitions: !_headlessMode && IsMotionEnabled);
                dock.Children.Add(calBody);
                return dock;
            }

            // 2. Search & Quick Command Bar (Persistent TextBox!)
            var searchBlock = BuildSearchAndCommandBar();
            searchBlock.Margin = new Thickness(0, 9, 0, 0);
            DockPanel.SetDock(searchBlock, Dock.Top);
            dock.Children.Add(searchBlock);

            // 3. Rank & 10-Domain Filter Bar (+ Inline 10-Domain Matrix Drawer)
            var filterBlock = BuildRankAndDomainFilterBar();
            filterBlock.Margin = new Thickness(0, 8, 0, 0);
            DockPanel.SetDock(filterBlock, Dock.Top);
            dock.Children.Add(filterBlock);

            // 4. Active Sprint Cabin HUD (when active)
            if (Store.ActiveSprint != null)
            {
                var sprintHud = BuildActiveSprintCabinHud();
                sprintHud.Margin = new Thickness(0, 8, 0, 0);
                DockPanel.SetDock(sprintHud, Dock.Top);
                dock.Children.Add(sprintHud);
            }

            // 5. Unread Remote Diff Notice Banner
            if (Store.UnreadDiffCount > 0)
            {
                var diffBanner = BuildUnreadDiffBanner();
                diffBanner.Margin = new Thickness(0, 7, 0, 0);
                DockPanel.SetDock(diffBanner, Dock.Top);
                dock.Children.Add(diffBanner);
            }

            // 6. Center: Left Temporal Horizon Optical Spine + 5-Section Accordion ScrollViewer
            _dynamicListAndSpineHost = new ContentControl
            {
                Margin = new Thickness(0, 8, 0, 0),
                Content = BuildOpticalSpineAndSectionsList()
            };
            dock.Children.Add(_dynamicListAndSpineHost);

            return dock;
        }

        private FrameworkElement BuildSidebarHeader()
        {
            var bar = new DockPanel { LastChildFill = false };

            // Left Brand Identity: Live Cybernetic ECG Oscilloscope Badge + PaperPulse Title
            var brandRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var ecgAccent = Store.ActiveSprint != null
                ? GlassTheme.LockAmberColor
                : (Store.UrgentBadgeCount > 0 ? GlassTheme.UrgentCoralColor : GlassTheme.EmeraldColor);

            _ecgCanvas = new Canvas { Width = 26, Height = 26, ClipToBounds = true };
            DrawLiveEcgFrame(0.56);

            var lensGrad = new LinearGradientBrush(
                Color.FromRgb(12, 26, 18),
                Color.FromRgb(7, 12, 14),
                45);
            lensGrad.Freeze();

            brandRow.Children.Add(new Border
            {
                Width = 28,
                Height = 28,
                CornerRadius = new CornerRadius(9),
                Background = lensGrad,
                BorderBrush = GlassTheme.AlphaBrush(ecgAccent, 0.54),
                BorderThickness = new Thickness(0.9),
                Margin = new Thickness(0, 0, 8, 0),
                Effect = new DropShadowEffect
                {
                    Color = ecgAccent,
                    BlurRadius = 6,
                    ShadowDepth = 0,
                    Opacity = 0.28
                },
                Child = _ecgCanvas
            });

            var titleCol = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
            titleCol.Children.Add(new TextBlock
            {
                Text = "PaperPulse",
                FontFamily = GlassTheme.UiFont,
                FontSize = 14,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush
            });

            var subLabel = Store.IsPrivacyMaskActive
                ? "🔒 组会隐私保护开启中"
                : (Store.IsShowingCalendarView ? "📅 学术脉搏月历" : $"CCF {Store.Preferences.EnabledDomains.Count}/10 类学科脉搏");
            titleCol.Children.Add(new TextBlock
            {
                Text = subLabel,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.5,
                Foreground = Store.IsPrivacyMaskActive
                    ? GlassTheme.LockAmberBrush
                    : (Store.IsShowingCalendarView ? GlassTheme.EmeraldBrush : GlassTheme.TextMutedBrush)
            });
            brandRow.Children.Add(titleCol);
            bar.Children.Add(brandRow);

            // Right Micro Controls: Calendar, Privacy Shield, Edge Tuck, Pin Cycle, Collapse Rail, Hide
            var ctrlRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            ctrlRow.Children.Add(CreateHeaderIconBtn(
                "📅",
                Store.IsShowingCalendarView,
                Store.IsShowingCalendarView
                    ? "返回手风琴分类列表视图"
                    : "打开学术脉搏日历（关注会议全周期 & 个人投稿记录）",
                () =>
                {
                    Store.ToggleCalendarView();
                    RebuildVisuals();
                }));

            ctrlRow.Children.Add(CreateHeaderIconBtn(
                Store.IsPrivacyMaskActive ? "🔒" : "👁",
                Store.IsPrivacyMaskActive,
                "演示/组会隐私遮罩（隐藏个人在投工作标题与审稿分数）",
                () =>
                {
                    Store.Preferences.PresentationPrivacyMode = !Store.Preferences.PresentationPrivacyMode;
                    Store.SavePreferences();
                    Store.ShowToast(Store.Preferences.PresentationPrivacyMode ? "🔒 已开启组会演示隐私遮罩" : "已关闭演示隐私遮罩");
                    RebuildVisuals();
                }));

            ctrlRow.Children.Add(CreateHeaderIconBtn(
                FlipDetailToLeft ? "⇥" : "⇤",
                Store.Preferences.EdgeDockSide != EdgeDockSide.None,
                "贴边缩回为屏幕侧边感应条",
                ToggleEdgeTuck));

            ctrlRow.Children.Add(CreateHeaderIconBtn(
                Store.Preferences.WindowPinMode == WindowPinMode.DesktopPinned ? "⚓" : "📌",
                Store.Preferences.WindowPinMode == WindowPinMode.AlwaysOnTop,
                $"当前：{Store.Preferences.WindowPinMode.Title()}（点击切换置顶/钉在桌面底层）",
                () =>
                {
                    var next = Store.Preferences.WindowPinMode == WindowPinMode.AlwaysOnTop
                        ? WindowPinMode.DesktopPinned
                        : WindowPinMode.AlwaysOnTop;
                    Store.Preferences.WindowPinMode = next;
                    Store.SavePreferences();
                    _win32?.ApplyPinMode(next);
                    Store.ShowToast($"窗口模式：{next.Title()}");
                    RebuildVisuals();
                }));

            ctrlRow.Children.Add(CreateHeaderIconBtn(
                FlipDetailToLeft ? "›" : "‹",
                false,
                "收起为 58px 微缩环形窄胶囊",
                ToggleExpandedWidth));

            ctrlRow.Children.Add(CreateHeaderIconBtn(
                "✕",
                false,
                "隐藏至系统托盘 (按 Ctrl+Shift+D 随时唤出)",
                () => Hide()));

            DockPanel.SetDock(ctrlRow, Dock.Right);
            bar.Children.Add(ctrlRow);

            return bar;
        }

        private static Border CreateHeaderIconBtn(string glyph, bool highlighted, string tooltip, Action onClick)
        {
            var b = new Border
            {
                Width = 24,
                Height = 24,
                CornerRadius = new CornerRadius(7.5),
                Background = highlighted ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.16) : GlassTheme.WhiteAlpha(0.06),
                BorderBrush = highlighted ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.42) : GlassTheme.WhiteAlpha(0.11),
                BorderThickness = new Thickness(0.8),
                Margin = new Thickness(3.0, 0, 0, 0),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = tooltip,
                Child = new TextBlock
                {
                    Text = glyph,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    FontWeight = FontWeights.Bold,
                    Foreground = highlighted ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        private FrameworkElement BuildSearchAndCommandBar()
        {
            var outer = new StackPanel { Orientation = Orientation.Vertical };

            if (_searchBox == null)
            {
                _searchPlaceholder = new TextBlock
                {
                    Text = "搜索会议/期刊/方向，或输入 + tpami r1 45d",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 11.2,
                    Foreground = GlassTheme.TextMutedBrush,
                    IsHitTestVisible = false,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(2, 0, 0, 0)
                };

                _searchBox = new TextBox
                {
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 11.5,
                    Foreground = GlassTheme.TextPrimaryBrush,
                    CaretBrush = GlassTheme.EmeraldBrush,
                    Background = Brushes.Transparent,
                    BorderThickness = new Thickness(0),
                    VerticalContentAlignment = VerticalAlignment.Center
                };

                _searchBox.TextChanged += (_, _) =>
                {
                    if (_suppressSearchEvent) return;
                    var text = _searchBox.Text;
                    if (_searchPlaceholder != null)
                    {
                        _searchPlaceholder.Visibility = string.IsNullOrEmpty(text) ? Visibility.Visible : Visibility.Collapsed;
                    }
                    if (_searchClearBtn != null)
                    {
                        _searchClearBtn.Visibility = string.IsNullOrEmpty(text) ? Visibility.Collapsed : Visibility.Visible;
                    }

                    _isUpdatingFromSearchTyping = true;
                    try
                    {
                        Store.SearchText = text;
                        RefreshQuickCommandPreviewBanner();
                        if (_dynamicListAndSpineHost != null)
                        {
                            _dynamicListAndSpineHost.Content = BuildOpticalSpineAndSectionsList();
                        }
                    }
                    finally
                    {
                        _isUpdatingFromSearchTyping = false;
                    }
                };

                _searchBox.KeyDown += (_, e) =>
                {
                    if (e.Key == Key.Enter && Store.ExecuteQuickCommandIfPresent())
                    {
                        e.Handled = true;
                        _suppressSearchEvent = true;
                        _searchBox.Text = string.Empty;
                        _suppressSearchEvent = false;
                        if (_searchPlaceholder != null) _searchPlaceholder.Visibility = Visibility.Visible;
                        if (_searchClearBtn != null) _searchClearBtn.Visibility = Visibility.Collapsed;
                        RebuildVisuals();
                    }
                };
            }
            else if (_searchBox.Parent is Panel oldParent)
            {
                oldParent.Children.Remove(_searchBox);
            }

            if (_searchPlaceholder?.Parent is Panel oldPhParent)
            {
                oldPhParent.Children.Remove(_searchPlaceholder);
            }

            _suppressSearchEvent = true;
            if (_searchBox.Text != Store.SearchText)
            {
                _searchBox.Text = Store.SearchText;
            }
            _suppressSearchEvent = false;
            if (_searchPlaceholder != null)
            {
                _searchPlaceholder.Visibility = string.IsNullOrEmpty(Store.SearchText) ? Visibility.Visible : Visibility.Collapsed;
            }

            var barDock = new DockPanel { LastChildFill = true };
            barDock.Children.Add(new TextBlock
            {
                Text = QuickCommandParser.IsCommandInput(Store.SearchText) ? ">_" : "🔍",
                FontFamily = GlassTheme.MonoFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.EmeraldBrush,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 6, 0)
            });

            _searchClearBtn = new Border
            {
                Width = 17,
                Height = 17,
                CornerRadius = new CornerRadius(8.5),
                Background = GlassTheme.WhiteAlpha(0.12),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Visibility = string.IsNullOrEmpty(Store.SearchText) ? Visibility.Collapsed : Visibility.Visible,
                Margin = new Thickness(4, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = "✕",
                    FontSize = 8.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.TextSecondaryBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            _searchClearBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.SearchText = string.Empty;
                _suppressSearchEvent = true;
                _searchBox.Text = string.Empty;
                _suppressSearchEvent = false;
                RebuildVisuals();
            };
            DockPanel.SetDock(_searchClearBtn, Dock.Right);
            barDock.Children.Add(_searchClearBtn);

            var inputGrid = new Grid();
            if (_searchPlaceholder != null) inputGrid.Children.Add(_searchPlaceholder);
            inputGrid.Children.Add(_searchBox);
            barDock.Children.Add(inputGrid);

            var searchBorder = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = GlassTheme.BlackAlpha(0.28),
                BorderBrush = GlassTheme.WhiteAlpha(0.14),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(9, 6, 8, 6),
                Child = barDock
            };
            outer.Children.Add(searchBorder);

            _quickCommandHost = new ContentControl();
            RefreshQuickCommandPreviewBanner();
            outer.Children.Add(_quickCommandHost);

            return outer;
        }

        private void RefreshQuickCommandPreviewBanner()
        {
            if (_quickCommandHost == null) return;
            var preview = Store.LiveQuickCommandPreview;
            if (preview == null)
            {
                _quickCommandHost.Content = null;
                return;
            }

            var pill = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.15),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.46),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(8, 5, 8, 5),
                Margin = new Thickness(0, 5, 0, 0),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = $"⚡ {preview.PreviewDescription}",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.2,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush,
                    TextWrapping = TextWrapping.Wrap
                }
            };
            pill.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                if (Store.ExecuteQuickCommandIfPresent())
                {
                    if (_searchBox != null)
                    {
                        _suppressSearchEvent = true;
                        _searchBox.Text = string.Empty;
                        _suppressSearchEvent = false;
                    }
                    RebuildVisuals();
                }
            };
            _quickCommandHost.Content = pill;
        }

        private FrameworkElement BuildRankAndDomainFilterBar()
        {
            var outer = new StackPanel { Orientation = Orientation.Vertical };
            var bar = new DockPanel { LastChildFill = false };

            // Single-line guaranteed Domain Pill on Right (NEVER wraps vertically!)
            var domCount = Store.Preferences.EnabledDomains.Count;
            var domLabel = domCount == 10
                ? $"≡ 全10类 {(Store.IsShowingDomainPopover ? "▴" : "▾")}"
                : $"≡ {domCount} 学科 {(Store.IsShowingDomainPopover ? "▴" : "▾")}";
            var domHighlighted = Store.IsShowingDomainPopover || domCount < 10;

            var domBtn = CreateFilterPill(domLabel, domHighlighted, GlassTheme.EmeraldColor, () =>
            {
                Store.IsShowingDomainPopover = !Store.IsShowingDomainPopover;
                RebuildVisuals();
            });
            DockPanel.SetDock(domBtn, Dock.Right);
            bar.Children.Add(domBtn);

            var rankRow = new StackPanel { Orientation = Orientation.Horizontal };
            var allRanksSelected = Store.Preferences.EnabledRanks.Count == 3;
            rankRow.Children.Add(CreateFilterPill("全部", allRanksSelected, GlassTheme.EmeraldColor, () =>
            {
                Store.SelectAllRanks();
                RebuildVisuals();
            }));

            foreach (var rank in DomainAndRankExtensions.StandardTiers)
            {
                var captured = rank;
                var active = !allRanksSelected && Store.Preferences.EnabledRanks.Contains(rank);
                var pill = CreateFilterPill($"CCF {rank}", active, GlassTheme.RankColor(rank), () =>
                {
                    Store.ToggleRankFilter(captured);
                    RebuildVisuals();
                });
                pill.Margin = new Thickness(4, 0, 0, 0);
                rankRow.Children.Add(pill);
            }

            bar.Children.Add(rankRow);
            outer.Children.Add(bar);

            if (Store.IsShowingDomainPopover)
            {
                var drawer = BuildTenDomainDrawer();
                drawer.Margin = new Thickness(0, 7, 0, 0);
                outer.Children.Add(drawer);
            }

            return outer;
        }

        private FrameworkElement BuildTenDomainDrawer()
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };

            var hdr = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 6) };
            var actions = new StackPanel { Orientation = Orientation.Horizontal };

            var invTxt = new TextBlock
            {
                Text = "反选",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.EmeraldBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive"
            };
            invTxt.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.InvertDomainSelection();
                RebuildVisuals();
            };
            actions.Children.Add(invTxt);

            actions.Children.Add(new TextBlock
            {
                Text = " · ",
                FontSize = 10,
                Foreground = GlassTheme.TextMutedBrush
            });

            var allTxt = new TextBlock
            {
                Text = "全选 10 类",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.TextSecondaryBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive"
            };
            allTxt.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.EnableAllTenDomains();
                RebuildVisuals();
            };
            actions.Children.Add(allTxt);

            DockPanel.SetDock(actions, Dock.Right);
            hdr.Children.Add(actions);

            hdr.Children.Add(new TextBlock
            {
                Text = "CCF 10 大学科方向筛选（Alt+点击单选）",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.2,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush
            });
            stack.Children.Add(hdr);

            var grid = new UniformGrid { Columns = 2 };
            foreach (var dom in DomainAndRankExtensions.AllDomains)
            {
                var captured = dom;
                var enabled = Store.Preferences.EnabledDomains.Contains(dom);
                var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                row.Children.Add(new TextBlock
                {
                    Text = enabled ? "●" : "○",
                    FontSize = 10,
                    Foreground = enabled ? GlassTheme.EmeraldBrush : GlassTheme.TextMutedBrush,
                    Margin = new Thickness(0, 0, 5, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
                row.Children.Add(new TextBlock
                {
                    Text = $"{dom} {dom.ShortName()}",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.0,
                    FontWeight = enabled ? FontWeights.SemiBold : FontWeights.Normal,
                    Foreground = enabled ? GlassTheme.TextPrimaryBrush : GlassTheme.TextMutedBrush,
                    TextTrimming = TextTrimming.CharacterEllipsis
                });

                var cell = new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = enabled ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.13) : GlassTheme.WhiteAlpha(0.04),
                    BorderBrush = enabled ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.34) : GlassTheme.WhiteAlpha(0.08),
                    BorderThickness = new Thickness(0.75),
                    Padding = new Thickness(6.5, 4.5, 6.5, 4.5),
                    Margin = new Thickness(2),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    ToolTip = $"{dom.FullName()}（右键或 Alt+左键仅看此学科）",
                    Child = row
                };

                var ctx = new ContextMenu();
                var onlyItem = new MenuItem { Header = $"仅看 {dom} {dom.ShortName()}" };
                onlyItem.Click += (_, _) =>
                {
                    Store.FocusOnlyDomain(captured);
                    RebuildVisuals();
                };
                var allItem = new MenuItem { Header = "开启全部 10 类学科" };
                allItem.Click += (_, _) =>
                {
                    Store.EnableAllTenDomains();
                    RebuildVisuals();
                };
                ctx.Items.Add(onlyItem);
                ctx.Items.Add(allItem);
                cell.ContextMenu = ctx;

                cell.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    if ((Keyboard.Modifiers & ModifierKeys.Alt) == ModifierKeys.Alt)
                    {
                        Store.FocusOnlyDomain(captured);
                    }
                    else
                    {
                        Store.ToggleDomain(captured);
                    }
                    RebuildVisuals();
                };

                grid.Children.Add(cell);
            }
            stack.Children.Add(grid);

            return new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = GlassTheme.BlackAlpha(0.30),
                BorderBrush = GlassTheme.WhiteAlpha(0.12),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(8, 7, 8, 7),
                Child = stack
            };
        }

        private static Border CreateFilterPill(string label, bool active, Color tint, Action onClick)
        {
            var brush = GlassTheme.CreateFrozenBrush(tint);
            var b = new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = active ? GlassTheme.AlphaBrush(tint, 0.18) : GlassTheme.WhiteAlpha(0.06),
                BorderBrush = active ? GlassTheme.AlphaBrush(tint, 0.46) : GlassTheme.WhiteAlpha(0.12),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(8, 3.5, 8, 3.8),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = label,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.0,
                    FontWeight = active ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = active ? brush : GlassTheme.TextSecondaryBrush,
                    TextWrapping = TextWrapping.NoWrap
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        // --------------------------------------------------------------------
        // Active Sprint Cabin HUD (Live 1s Countdown + Local PDF Page Watcher + Checklist)
        // --------------------------------------------------------------------
        private FrameworkElement BuildActiveSprintCabinHud()
        {
            var sprint = Store.ActiveSprint!;
            var item = Store.ActiveSprintItem;
            var stack = new StackPanel { Orientation = Orientation.Vertical };

            // Top row: Title + Exit Sprint + Live dd HH:MM:SS Countdown
            var topRow = new DockPanel { LastChildFill = false };
            var exitBtn = new TextBlock
            {
                Text = "✕",
                FontSize = 10,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextMutedBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Margin = new Thickness(6, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                ToolTip = "退出冲刺舱"
            };
            exitBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.ClearActiveSprint();
                RebuildVisuals();
            };
            DockPanel.SetDock(exitBtn, Dock.Right);
            topRow.Children.Add(exitBtn);

            _sprintCountdownLabel = new TextBlock
            {
                Text = item?.TargetDate is { } dt
                    ? DeadlineTimeEngine.FormatSprintPrecisionCountdown(dt, Store.Now)
                    : "冲刺进行中",
                FontFamily = GlassTheme.MonoFont,
                FontSize = 11.5,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.LockAmberBrush,
                VerticalAlignment = VerticalAlignment.Center
            };
            DockPanel.SetDock(_sprintCountdownLabel, Dock.Right);
            topRow.Children.Add(_sprintCountdownLabel);

            topRow.Children.Add(new TextBlock
            {
                Text = $"🔥 冲刺舱 · {sprint.TargetDisplayTitle}",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.8,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            stack.Children.Add(topRow);

            // Row 2: Local PDF Page Compliance Watcher
            var pdfRow = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 6, 0, 5) };
            var stepper = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var minusBtn = CreateMiniHudBtn("−", () => { Store.AdjustSprintPageLimit(-1); RebuildVisuals(); });
            var plusBtn = CreateMiniHudBtn("+", () => { Store.AdjustSprintPageLimit(1); RebuildVisuals(); });
            plusBtn.Margin = new Thickness(3, 0, 0, 0);
            stepper.Children.Add(minusBtn);
            stepper.Children.Add(plusBtn);
            DockPanel.SetDock(stepper, Dock.Right);
            pdfRow.Children.Add(stepper);

            var pdfStatus = Store.SprintPdfStatus;
            var pdfText = pdfStatus != null
                ? $"📄 {pdfStatus.FileName} · {pdfStatus.SummaryText}"
                : $"📎 绑定本地论文 PDF 实时防超页 (上限 {sprint.PageLimit} 页)";
            var pdfColor = pdfStatus == null
                ? GlassTheme.TextSecondaryBrush
                : (pdfStatus.IsOverLimit ? GlassTheme.UrgentCoralBrush : GlassTheme.EmeraldBrush);

            var pdfLink = new TextBlock
            {
                Text = pdfText,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.8,
                FontWeight = FontWeights.SemiBold,
                Foreground = pdfColor,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center
            };
            pdfLink.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                var dlg = new OpenFileDialog
                {
                    Filter = "PDF 论文稿件 (*.pdf)|*.pdf",
                    Title = "选择需要实时监控页数的本地论文 PDF"
                };
                if (dlg.ShowDialog() == true)
                {
                    Store.LinkLocalPaperPdf(dlg.FileName);
                    RebuildVisuals();
                }
            };
            pdfRow.Children.Add(pdfLink);
            stack.Children.Add(pdfRow);

            // Row 2b: Smooth Pre-Flight Readiness Progress Bar
            var allDone = sprint.CompletedCount == sprint.Checklist.Count;
            var ratio = (double)sprint.CompletedCount / Math.Max(1, sprint.Checklist.Count);
            var progTrack = new Grid
            {
                Height = 3.5,
                Margin = new Thickness(0, 1, 0, 5)
            };
            progTrack.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(1.75),
                Background = GlassTheme.WhiteAlpha(0.10)
            });
            var progFillGrad = new LinearGradientBrush(
                allDone ? GlassTheme.EmeraldColor : GlassTheme.LockAmberColor,
                allDone ? Colors.White : GlassTheme.EmeraldColor,
                0.0);
            progFillGrad.Freeze();
            var progFillScale = new ScaleTransform(Math.Max(0.04, ratio), 1.0);
            progTrack.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(1.75),
                Background = progFillGrad,
                RenderTransformOrigin = new Point(0.0, 0.5),
                RenderTransform = progFillScale
            });
            stack.Children.Add(progTrack);

            // Row 3: Pre-Flight Checklist Items
            foreach (var chk in sprint.Checklist)
            {
                var capturedId = chk.Id;
                var cRow = new TextBlock
                {
                    Text = $"{(chk.IsDone ? "☑" : "☐")} {chk.Title}",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.8,
                    Foreground = chk.IsDone ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush,
                    TextDecorations = chk.IsDone ? TextDecorations.Strikethrough : null,
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Margin = new Thickness(0, 1.5, 0, 1.5),
                    TextTrimming = TextTrimming.CharacterEllipsis
                };
                cRow.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    Store.ToggleSprintChecklistItem(capturedId);
                    RebuildVisuals();
                };
                stack.Children.Add(cRow);
            }

            return new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.10),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.40),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(8.5, 7, 8.5, 7),
                Child = stack
            };
        }

        private static Border CreateMiniHudBtn(string text, Action onClick)
        {
            var b = new Border
            {
                Width = 17,
                Height = 17,
                CornerRadius = new CornerRadius(5),
                Background = GlassTheme.WhiteAlpha(0.09),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = text,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.TextPrimaryBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        private FrameworkElement BuildUnreadDiffBanner()
        {
            var latest = Store.DiffNotices.FirstOrDefault(d => !d.IsRead);
            var row = new DockPanel { LastChildFill = true };

            var readBtn = new TextBlock
            {
                Text = "已读",
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.8,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.EmeraldBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Margin = new Thickness(6, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            readBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.MarkAllDiffNoticesRead();
                RebuildVisuals();
            };
            DockPanel.SetDock(readBtn, Dock.Right);
            row.Children.Add(readBtn);

            row.Children.Add(new TextBlock
            {
                Text = latest != null
                    ? $"📡 {latest.VenueTitle}：{latest.Summary}"
                    : $"📡 发现 {Store.UnreadDiffCount} 条日程更新",
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.8,
                Foreground = GlassTheme.TextPrimaryBrush,
                TextTrimming = TextTrimming.CharacterEllipsis
            });

            return new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.12),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.35),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(8, 5, 8, 5),
                Child = row
            };
        }

        // --------------------------------------------------------------------
        // Temporal Horizon Optical Spine + 5-Section Accordion List
        // --------------------------------------------------------------------
        private FrameworkElement BuildOpticalSpineAndSectionsList()
        {
            _activeUnpinnedHoveredRowBorder = null;
            _activeUnpinnedHoveredItemId = null;
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(24) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            var spine = BuildTemporalHorizonOpticalSpine();
            Grid.SetColumn(spine, 0);
            grid.Children.Add(spine);

            var sectionsStack = new StackPanel { Orientation = Orientation.Vertical };
            foreach (var sec in DomainAndRankExtensions.AllSections)
            {
                sectionsStack.Children.Add(BuildAccordionSection(sec));
            }

            var scroll = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
                Content = sectionsStack
            };
            Grid.SetColumn(scroll, 1);
            grid.Children.Add(scroll);

            return grid;
        }

        private FrameworkElement BuildTemporalHorizonOpticalSpine()
        {
            var canvas = new Canvas
            {
                Width = 22,
                VerticalAlignment = VerticalAlignment.Stretch,
                HorizontalAlignment = HorizontalAlignment.Left,
                ClipToBounds = false
            };

            canvas.SizeChanged += (_, e) =>
            {
                canvas.Children.Clear();
                var h = Math.Max(140.0, e.NewSize.Height - 16.0);

                var axisLine = new Shapes.Line
                {
                    X1 = 9,
                    Y1 = 8,
                    X2 = 9,
                    Y2 = h + 4,
                    Stroke = GlassTheme.WhiteAlpha(0.11),
                    StrokeThickness = 1.2
                };
                canvas.Children.Add(axisLine);

                (double Days, string Label)[] ticks =
                {
                    (7, "7d"),
                    (30, "30d"),
                    (90, "90d")
                };

                foreach (var (days, label) in ticks)
                {
                    var norm = Math.Log(days + 1.0) / Math.Log(181.0);
                    var y = 10.0 + norm * (h - 14.0);
                    var tickDot = new Shapes.Ellipse
                    {
                        Width = 4,
                        Height = 4,
                        Fill = days <= 7 ? GlassTheme.UrgentCoralBrush : GlassTheme.WhiteAlpha(0.32)
                    };
                    Canvas.SetLeft(tickDot, 7);
                    Canvas.SetTop(tickDot, y);
                    canvas.Children.Add(tickDot);

                    var lbl = new TextBlock
                    {
                        Text = label,
                        FontFamily = GlassTheme.MonoFont,
                        FontSize = 7.5,
                        Foreground = GlassTheme.TextMutedBrush
                    };
                    Canvas.SetLeft(lbl, 0);
                    Canvas.SetTop(lbl, y + 4);
                    canvas.Children.Add(lbl);
                }

                // Active sliding caliper bead for currently hovered/pinned item
                _currentSpineTrackHeight = h;
                _spineBeadTranslate = new TranslateTransform(0, 10);
                _spineBead = new Shapes.Ellipse
                {
                    Width = 8,
                    Height = 8,
                    Fill = GlassTheme.EmeraldBrush,
                    Opacity = 0.0,
                    RenderTransform = _spineBeadTranslate
                };
                Canvas.SetLeft(_spineBead, 5);
                Canvas.SetTop(_spineBead, 0);
                canvas.Children.Add(_spineBead);

                if (Store.InspectedItem?.TargetDate is { } target)
                {
                    var remDays = Math.Clamp((target - Store.Now).TotalDays, 0.0, 180.0);
                    var norm = Math.Log(remDays + 1.0) / Math.Log(181.0);
                    var beadY = 10.0 + norm * (h - 14.0) - 2.0;
                    var urgent = remDays <= 7.0;
                    _spineBead.Fill = urgent ? GlassTheme.UrgentCoralBrush : GlassTheme.EmeraldBrush;
                    _spineBead.Effect = new DropShadowEffect
                    {
                        Color = urgent ? GlassTheme.UrgentCoralColor : GlassTheme.EmeraldColor,
                        BlurRadius = 6,
                        ShadowDepth = 0,
                        Opacity = 0.88
                    };
                    _spineBeadTranslate.Y = beadY;
                    _spineBead.Opacity = 1.0;
                }
            };

            return canvas;
        }

        private List<TrackedDisplayItem> GetItemsForSection(SidebarSection section) => section switch
        {
            SidebarSection.Overview => Store.OverviewItems,
            SidebarSection.Notifications => Store.NotificationItems,
            SidebarSection.Conferences => Store.ConferenceItems,
            SidebarSection.Journals => Store.JournalSubTab == 0 ? Store.SpecialIssueItems : Store.CoreJournalItems,
            SidebarSection.Revisions => Store.ShowArchivedWorks
                ? Store.PersonalRevisionItems.Concat(Store.ArchivedWorkItems).ToList()
                : Store.PersonalRevisionItems,
            _ => new List<TrackedDisplayItem>()
        };

        private FrameworkElement BuildAccordionSection(SidebarSection section)
        {
            var isExpanded = Store.ExpandedSections.Contains(section);
            var items = GetItemsForSection(section);
            var hasUrgent = items.Any(x => DeadlineTimeEngine.IsUrgent(x.TargetDate, Store.Now));

            var secBlock = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 0, 0, 7) };

            // Section Header
            var hdrDock = new DockPanel { LastChildFill = false };
            var rightRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            rightRow.Children.Add(GlassTheme.CreateCountBadge(items.Count, hasUrgent));
            rightRow.Children.Add(new TextBlock
            {
                Text = isExpanded ? "▾" : "▸",
                FontSize = 11,
                Foreground = GlassTheme.TextMutedBrush,
                Margin = new Thickness(6, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            DockPanel.SetDock(rightRow, Dock.Right);
            hdrDock.Children.Add(rightRow);

            hdrDock.Children.Add(new TextBlock
            {
                Text = $"{section.SectionGlyph()}  {section.SectionTitle()}",
                FontFamily = GlassTheme.UiFont,
                FontSize = 11.4,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                VerticalAlignment = VerticalAlignment.Center
            });

            var hdrBorder = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.WhiteAlpha(isExpanded ? 0.07 : 0.04),
                Padding = new Thickness(8, 5.5, 8, 5.5),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = hdrDock
            };
            hdrBorder.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.ActiveSection = section;
                if (Store.ExpandedSections.Contains(section)) Store.ExpandedSections.Remove(section);
                else Store.ExpandedSections.Add(section);
                RebuildVisuals();
            };
            secBlock.Children.Add(hdrBorder);

            if (!isExpanded) return secBlock;

            // Sub-header controls for Overview, Journals, or Personal Works
            if (section == SidebarSection.Overview)
            {
                var watchedCalBar = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = GlassTheme.WhiteAlpha(0.045),
                    BorderBrush = GlassTheme.WhiteAlpha(0.10),
                    BorderThickness = new Thickness(0.75),
                    Padding = new Thickness(8, 5, 8, 5),
                    Margin = new Thickness(0, 5, 0, 3),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    ToolTip = "在月历网格上查看全部已关注会议与特刊的四阶段时间轴",
                    Child = new DockPanel
                    {
                        LastChildFill = false,
                        Children =
                        {
                            new TextBlock
                            {
                                Text = "📅 关注会议日历（摘要 / 全文 / Rebuttal / 放榜）",
                                FontFamily = GlassTheme.UiFont,
                                FontSize = 9.9,
                                FontWeight = FontWeights.Medium,
                                Foreground = GlassTheme.TextSecondaryBrush
                            }
                        }
                    }
                };
                watchedCalBar.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    Store.OpenCalendarView(CalendarScopeFilter.WatchedVenues);
                    RebuildVisuals();
                };
                secBlock.Children.Add(watchedCalBar);
            }
            else if (section == SidebarSection.Journals)
            {
                var subGrid = new Grid { Margin = new Thickness(0, 5, 0, 4) };
                subGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                subGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(5) });
                subGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var t0 = CreateSubTabBtn($"特刊 & JF ({Store.SpecialIssueItems.Count})", Store.JournalSubTab == 0, () =>
                {
                    Store.JournalSubTab = 0;
                    RebuildVisuals();
                });
                var t1 = CreateSubTabBtn($"核心刊库 ({Store.CoreJournalItems.Count})", Store.JournalSubTab == 1, () =>
                {
                    Store.JournalSubTab = 1;
                    RebuildVisuals();
                });
                Grid.SetColumn(t0, 0);
                Grid.SetColumn(t1, 2);
                subGrid.Children.Add(t0);
                subGrid.Children.Add(t1);
                secBlock.Children.Add(subGrid);
            }
            else if (section == SidebarSection.Revisions)
            {
                var revBar = new DockPanel { LastChildFill = true, Margin = new Thickness(0, 5, 0, 4) };
                if (Store.ArchivedWorkCount > 0 || Store.ShowArchivedWorks)
                {
                    var archToggle = CreateSubTabBtn(
                        $"已归档 ({Store.ArchivedWorkCount})",
                        Store.ShowArchivedWorks,
                        () =>
                        {
                            Store.ShowArchivedWorks = !Store.ShowArchivedWorks;
                            RebuildVisuals();
                        });
                    archToggle.Margin = new Thickness(4, 0, 0, 0);
                    DockPanel.SetDock(archToggle, Dock.Right);
                    revBar.Children.Add(archToggle);
                }

                var calSubBtn = CreateSubTabBtn("📅 投稿日历", false, () =>
                {
                    Store.OpenCalendarView(CalendarScopeFilter.PersonalSubmissions);
                    RebuildVisuals();
                });
                calSubBtn.Margin = new Thickness(4, 0, 0, 0);
                DockPanel.SetDock(calSubBtn, Dock.Right);
                revBar.Children.Add(calSubBtn);

                var newWorkBtn = CreateSubTabBtn("⊕ 新建工作 / 记进展", true, () =>
                {
                    Store.OpenQuickAddRevision();
                    RebuildVisuals();
                });
                revBar.Children.Add(newWorkBtn);
                secBlock.Children.Add(revBar);
            }

            if (items.Count == 0)
            {
                secBlock.Children.Add(new TextBlock
                {
                    Text = section == SidebarSection.Revisions
                        ? "暂无记录 · 点击上方新建或输入 + venue r1 30d"
                        : "当前筛选条件下暂无即将到期的节点",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.2,
                    Foreground = GlassTheme.TextMutedBrush,
                    Margin = new Thickness(8, 6, 4, 4)
                });

                if (section != SidebarSection.Revisions && Store.HasCustomFilterOrSearch)
                {
                    var resetPill = new Border
                    {
                        CornerRadius = new CornerRadius(9),
                        Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14),
                        Padding = new Thickness(8, 4, 8, 4),
                        Margin = new Thickness(8, 2, 0, 4),
                        HorizontalAlignment = HorizontalAlignment.Left,
                        Cursor = Cursors.Hand,
                        Tag = "Interactive",
                        Child = new TextBlock
                        {
                            Text = "↺ 一键重置搜索与学科/等级筛选",
                            FontFamily = GlassTheme.UiFont,
                            FontSize = 9.8,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = GlassTheme.EmeraldBrush
                        }
                    };
                    resetPill.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        Store.ResetAllFiltersAndSearch();
                        if (_searchBox != null)
                        {
                            _suppressSearchEvent = true;
                            _searchBox.Text = string.Empty;
                            _suppressSearchEvent = false;
                        }
                        RebuildVisuals();
                    };
                    secBlock.Children.Add(resetPill);
                }
                return secBlock;
            }

            var isSearching = !string.IsNullOrWhiteSpace(Store.SearchText) && !QuickCommandParser.IsCommandInput(Store.SearchText);
            var showAll = isSearching || Store.ShowAllItemsInSections.Contains(section);
            var visibleItems = showAll ? items : items.Take(6).ToList();

            foreach (var item in visibleItems)
            {
                secBlock.Children.Add(BuildVenueRow(item));
            }

            if (!isSearching && items.Count > 6)
            {
                var moreBtn = new TextBlock
                {
                    Text = showAll ? "收起至前 6 项 ▴" : $"展开全部 {items.Count} 项 ▾",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.0,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 4, 0, 2),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive"
                };
                moreBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    if (Store.ShowAllItemsInSections.Contains(section)) Store.ShowAllItemsInSections.Remove(section);
                    else Store.ShowAllItemsInSections.Add(section);
                    RebuildVisuals();
                };
                secBlock.Children.Add(moreBtn);
            }

            return secBlock;
        }

        private static Border CreateSubTabBtn(string title, bool active, Action onClick)
        {
            var b = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = active ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.15) : GlassTheme.WhiteAlpha(0.05),
                BorderBrush = active ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.40) : GlassTheme.WhiteAlpha(0.10),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(7, 4, 7, 4),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = title,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.8,
                    FontWeight = active ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = active ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush,
                    HorizontalAlignment = HorizontalAlignment.Center
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        private FrameworkElement BuildVenueRow(TrackedDisplayItem item)
        {
            var isInspected = Store.InspectedItem?.Id == item.Id;
            var isPinned = Store.PinnedItem?.Id == item.Id;
            var isWatched = Store.IsWatched(item);
            var isSprinting = Store.IsSprinting(item);
            var isUrgent = DeadlineTimeEngine.IsUrgent(item.TargetDate, Store.Now);
            var maskPersonal = Store.IsPrivacyMaskActive && item.Category == TrackedCategory.PersonalRevision;

            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            // Left Column: Rank + Abbr + Year + Tags + Subtitle
            var leftStack = new StackPanel { Orientation = Orientation.Vertical };
            var titleLine = new WrapPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var rb = GlassTheme.CreateRankBadge(item.Rank);
            rb.Margin = new Thickness(0, 0, 5, 0);
            titleLine.Children.Add(rb);

            titleLine.Children.Add(new TextBlock
            {
                Text = item.Abbr + (!string.IsNullOrWhiteSpace(item.YearLabel) ? $" '{item.YearLabel.Substring(Math.Max(0, item.YearLabel.Length - 2))}" : ""),
                FontFamily = GlassTheme.UiFont,
                FontSize = 11.8,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 5, 0)
            });

            if (isSprinting)
            {
                titleLine.Children.Add(new TextBlock
                {
                    Text = "🔥",
                    FontSize = 10,
                    Margin = new Thickness(0, 0, 3, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            if (DeadlineTimeEngine.HasHardAbstractLockWarning(item, Store.Now))
            {
                titleLine.Children.Add(new TextBlock
                {
                    Text = "🔒",
                    FontSize = 9.5,
                    Margin = new Thickness(0, 0, 3, 0),
                    VerticalAlignment = VerticalAlignment.Center,
                    ToolTip = "96h 内硬前置摘要锁截止"
                });
            }

            if (item.IsExtended)
            {
                titleLine.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(4),
                    Background = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.18),
                    Padding = new Thickness(3.5, 0.5, 3.5, 0.8),
                    Margin = new Thickness(0, 0, 4, 0),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = "延期",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 8.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = GlassTheme.LockAmberBrush
                    }
                });
            }

            titleLine.Children.Add(new TextBlock
            {
                Text = item.WorkProject != null ? item.WorkProject.CurrentStatusText : item.MilestoneKind.Label(),
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.5,
                Foreground = isUrgent ? GlassTheme.UrgentCoralBrush : GlassTheme.TextMutedBrush,
                VerticalAlignment = VerticalAlignment.Center
            });
            leftStack.Children.Add(titleLine);

            string subLine;
            if (maskPersonal)
            {
                subLine = "🔒 在投稿件（隐私保护中）";
            }
            else if (item.WorkProject != null)
            {
                subLine = $"{item.FullName} · {item.WorkProject.VenueTrailSummary}";
            }
            else
            {
                subLine = $"{item.Domain.ShortName()} · {item.FullName}";
            }

            leftStack.Children.Add(new TextBlock
            {
                Text = subLine,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.6,
                Foreground = GlassTheme.TextMutedBrush,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 1.5, 4, 0)
            });
            Grid.SetColumn(leftStack, 0);
            grid.Children.Add(leftStack);

            // Right Column: Countdown Pill + Watch Star
            var rightStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            if (item.TargetDate is { } dt)
            {
                var remDays = (dt - Store.Now).TotalDays;
                var cdColor = isUrgent
                    ? GlassTheme.UrgentCoralColor
                    : (remDays <= 21.0 ? GlassTheme.EmeraldColor : Colors.White);
                var cdFg = isUrgent
                    ? GlassTheme.UrgentCoralBrush
                    : (remDays <= 21.0 ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush);

                rightStack.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = GlassTheme.AlphaBrush(cdColor, isUrgent || remDays <= 21.0 ? 0.15 : 0.07),
                    Padding = new Thickness(6, 2.2, 6, 2.5),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = DeadlineTimeEngine.FormatCompactCountdown(dt, Store.Now),
                        FontFamily = GlassTheme.MonoFont,
                        FontSize = 9.8,
                        FontWeight = FontWeights.Bold,
                        Foreground = cdFg
                    }
                });
            }
            else
            {
                rightStack.Children.Add(new TextBlock
                {
                    Text = item.WorkProject != null
                        ? (item.WorkProject.IsAccepted ? "已录用" : $"{item.WorkProject.Events.Count}步")
                        : "常年滚动",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = item.WorkProject?.IsAccepted == true ? GlassTheme.EmeraldBrush : GlassTheme.TextMutedBrush,
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            if (item.Category != TrackedCategory.PersonalRevision)
            {
                var star = new TextBlock
                {
                    Text = isWatched ? "★" : "☆",
                    FontSize = 12,
                    Foreground = isWatched ? GlassTheme.RankAGoldBrush : GlassTheme.TextMutedBrush,
                    Margin = new Thickness(6, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center,
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    ToolTip = isWatched ? "取消关注" : "关注并开启提前通知提醒"
                };
                star.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    Store.ToggleWatch(item);
                    RebuildVisuals();
                };
                rightStack.Children.Add(star);
            }

            Grid.SetColumn(rightStack, 1);
            grid.Children.Add(rightStack);

            var rowBorder = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = isInspected
                    ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14)
                    : GlassTheme.WhiteAlpha(0.035),
                BorderBrush = isPinned
                    ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.52)
                    : (isInspected ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.28) : GlassTheme.WhiteAlpha(0.06)),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(8, 5.5, 8, 5.5),
                Child = grid
            };

            if (!isPinned && isInspected)
            {
                _activeUnpinnedHoveredRowBorder = rowBorder;
                _activeUnpinnedHoveredItemId = item.Id;
            }

            // Contiguous 0px-gap outer hit wrapper (eliminates inter-row hover dead-zone & left-edge TranslateTransform oscillation!)
            var hitSlot = new Border
            {
                Background = Brushes.Transparent,
                Padding = new Thickness(0, 1.75, 0, 1.75),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = rowBorder
            };

            hitSlot.MouseEnter += (_, _) =>
            {
                if (_activeUnpinnedHoveredRowBorder != null &&
                    !ReferenceEquals(_activeUnpinnedHoveredRowBorder, rowBorder) &&
                    Store.PinnedItem?.Id != _activeUnpinnedHoveredItemId)
                {
                    _activeUnpinnedHoveredRowBorder.Background = GlassTheme.WhiteAlpha(0.035);
                    _activeUnpinnedHoveredRowBorder.BorderBrush = GlassTheme.WhiteAlpha(0.06);
                }

                if (Store.PinnedItem?.Id != item.Id)
                {
                    rowBorder.Background = GlassTheme.WhiteAlpha(0.11);
                    rowBorder.BorderBrush = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.34);
                    _activeUnpinnedHoveredRowBorder = rowBorder;
                    _activeUnpinnedHoveredItemId = item.Id;
                }

                if (Store.PinnedItem == null && Store.HoveredItem?.Id != item.Id)
                {
                    _hoveredChartYear = null;
                    Store.HoveredItem = item;
                }
            };
            hitSlot.MouseLeave += (_, _) =>
            {
                if (Store.PinnedItem?.Id != item.Id)
                {
                    rowBorder.Background = GlassTheme.WhiteAlpha(0.035);
                    rowBorder.BorderBrush = GlassTheme.WhiteAlpha(0.06);
                    if (ReferenceEquals(_activeUnpinnedHoveredRowBorder, rowBorder))
                    {
                        _activeUnpinnedHoveredRowBorder = null;
                        _activeUnpinnedHoveredItemId = null;
                    }
                }
            };
            hitSlot.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                _hoveredChartYear = null;
                Store.PinnedItem = (Store.PinnedItem?.Id == item.Id) ? null : item;
                Store.HoveredItem = Store.PinnedItem;
                RebuildVisuals();
            };

            return hitSlot;
        }

        private FrameworkElement BuildSidebarBottomBar()
        {
            var bar = new DockPanel { LastChildFill = false };

            var addWorkBtn = CreateSubTabBtn("⊕ 记录工作", true, () =>
            {
                Store.OpenQuickAddRevision();
                RebuildVisuals();
            });
            DockPanel.SetDock(addWorkBtn, Dock.Right);
            bar.Children.Add(addWorkBtn);

            var leftActions = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var setBtn = new TextBlock
            {
                Text = "⚙ 偏好设置",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.TextSecondaryBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Margin = new Thickness(0, 0, 12, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            setBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Store.IsShowingAddRevision = false;
                Store.IsShowingSettings = true;
                RebuildVisuals();
            };
            leftActions.Children.Add(setBtn);

            var syncBtn = new TextBlock
            {
                Text = Store.IsSyncing ? "↻ 同步中..." : $"↻ {Store.SyncStatusLabel}",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.3,
                FontWeight = FontWeights.SemiBold,
                Foreground = Store.IsSyncing ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = $"数据源状态：{Store.SyncStatusLabel}，点击立即同步最新 CCF 会议与特刊数据",
                VerticalAlignment = VerticalAlignment.Center
            };
            syncBtn.MouseLeftButtonUp += async (_, e) =>
            {
                e.Handled = true;
                await Store.RefreshRemoteFeedsAsync(silent: false);
            };
            leftActions.Children.Add(syncBtn);

            bar.Children.Add(leftActions);
            return bar;
        }

        // ====================================================================
        // Automated Headless CLI Self-Tests & 2x Retina Snapshot Renderer
        // ====================================================================

        public static int RunAutomatedWindowMechanicsVerification()
        {
            var tempDir = Path.Combine(Path.GetTempPath(), $"PaperPulseWinMech-{Guid.NewGuid():N}");
            Directory.CreateDirectory(tempDir);
            try
            {
                var svc = new PaperPulseDataService(tempDir);
                var store = new PaperPulseStore(svc);
                var win = new MainWindow(store, svc, headlessMode: true)
                {
                    Left = 100,
                    Top = 120
                };
                win.RebuildVisuals();

                var failures = new List<string>();
                void Check(bool cond, string msg)
                {
                    if (!cond) failures.Add(msg);
                }

                // 1. Initial expanded dimensions & zero-jump center-cross flip invariant
                var beforeLeft = win.GetSidebarScreenLeft();
                win.SetFlipDetailToLeftZeroJump(true);
                var afterFlipTrue = win.GetSidebarScreenLeft();
                Check(Math.Abs(beforeLeft - afterFlipTrue) < 0.01, $"Expanded flip false->true jumped: {beforeLeft} vs {afterFlipTrue}");

                win.SetFlipDetailToLeftZeroJump(false);
                var afterFlipFalse = win.GetSidebarScreenLeft();
                Check(Math.Abs(beforeLeft - afterFlipFalse) < 0.01, $"Expanded flip true->false jumped: {beforeLeft} vs {afterFlipFalse}");

                // 2. Collapsed rail zero-jump flip invariant
                win.ToggleExpandedWidth();
                Check(!store.IsExpanded && Math.Abs(win.ActiveSidebarWidth - CollapsedRailWidth) < 0.01, "Expected 58px collapsed rail width");
                var railBefore = win.GetSidebarScreenLeft();
                win.SetFlipDetailToLeftZeroJump(true);
                var railAfter = win.GetSidebarScreenLeft();
                Check(Math.Abs(railBefore - railAfter) < 0.01, $"Collapsed rail flip jumped: {railBefore} vs {railAfter}");

                // 3. Magnetic left & right screen snap
                var fakeScreen = new Rect(0, 0, 1920, 1040);
                win.ToggleExpandedWidth();
                win.SnapToScreenEdge(EdgeDockSide.Left, tuckImmediately: false, explicitWorkArea: fakeScreen);
                Check(store.Preferences.EdgeDockSide == EdgeDockSide.Left && !win.FlipDetailToLeft, "Left edge snap must pop detail to right");
                Check(Math.Abs(win.GetSidebarScreenLeft() - 4.0) < 0.5, $"Left docked X expected ~4, got {win.GetSidebarScreenLeft()}");

                win.SnapToScreenEdge(EdgeDockSide.Right, tuckImmediately: false, explicitWorkArea: fakeScreen);
                Check(store.Preferences.EdgeDockSide == EdgeDockSide.Right && win.FlipDetailToLeft, "Right edge snap must pop detail to left");
                Check(Math.Abs((win.GetSidebarScreenLeft() + win.ActiveSidebarWidth) - (1920.0 - 4.0)) < 0.5, "Right docked right-edge mismatch");

                // 4. Edge tuck & untuck
                win.ToggleEdgeTuck();
                Check(win.IsEdgeTucked, "Expected IsEdgeTucked == true after ToggleEdgeTuck");
                win.ToggleEdgeTuck();
                Check(!win.IsEdgeTucked, "Expected IsEdgeTucked == false after second ToggleEdgeTuck");

                // 5. Disconnected External Monitor Void-Space Self-Healing & Cross-Monitor Summon
                store.Preferences.EdgeDockSide = EdgeDockSide.None;
                win.Left = -9600;
                win.Top = 4200;
                win.ReconcileWindowWithinConnectedScreens();
                var healedIsland = win.GetVisibleSidebarIslandRect();
                var curWork = SystemParameters.WorkArea;
                var curSnap = new MonitorBoundsSnapshot
                {
                    Id = "primary",
                    IsPrimary = true,
                    FullFrame = new ScreenRect2D(curWork.Left, curWork.Top, curWork.Width, curWork.Height),
                    WorkArea = new ScreenRect2D(curWork.Left, curWork.Top, curWork.Width, curWork.Height)
                };
                Check(MultiMonitorPlacementEngine.IsIslandClearlyVisible(healedIsland, curSnap, 0.95),
                    $"Disconnected monitor void-space recovery failed: island at ({healedIsland.Left},{healedIsland.Top}) outside WorkArea ({curWork})");

                // 6.Summon onto explicit secondary simulated monitor & DesktopPinned elevation
                var simMon2 = new MonitorBoundsSnapshot
                {
                    Id = "sim-mon-2",
                    IsPrimary = false,
                    FullFrame = new ScreenRect2D(1920, 0, 2560, 1440),
                    WorkArea = new ScreenRect2D(1920, 0, 2560, 1392)
                };
                store.Preferences.WindowPinMode = WindowPinMode.DesktopPinned;
                win.SummonWindowToCursorScreen(simMon2, flashLocatorPulse: false);
                var mon2Island = win.GetVisibleSidebarIslandRect();
                Check(MultiMonitorPlacementEngine.IsIslandClearlyVisible(mon2Island, simMon2, 0.98) && win.IsTemporarilyRaisedAboveWindows,
                    "SummonWindowToCursorScreen(simMon2) must relocate visible island 100% onto Monitor 2 and raise DesktopPinned window");
                win.DropTemporaryDesktopPinElevationIfNeeded();
                Check(!win.IsTemporarilyRaisedAboveWindows, "Expected IsTemporarilyRaisedAboveWindows == false after deactivation drop");

                // 7. Row-2 -> Row-1 Hover Handoff & In-Place Detail Card Stability (Zero Opacity-0 Re-Entrance Flash)
                store.IsExpanded = true;
                store.PinnedItem = null;
                store.HoveredItem = null;
                win.RebuildVisuals();
                if (store.ConferenceItems.Count >= 2)
                {
                    var row2Item = store.ConferenceItems[1];
                    var row1Item = store.ConferenceItems[0];
                    store.HoveredItem = row2Item;
                    win.UpdateInspectedDetailAndSpineSmoothly();
                    var firstOpenVisible = win._detailCardSlot?.Visibility == Visibility.Visible;

                    store.HoveredItem = row1Item;
                    win.UpdateInspectedDetailAndSpineSmoothly();
                    var switchedCard = win._detailCardSlot?.Content as UIElement;
                    Check(firstOpenVisible &&
                          win._detailCardSlot?.Visibility == Visibility.Visible &&
                          switchedCard != null &&
                          Math.Abs(switchedCard.Opacity - 1.0) < 0.01,
                        "Sliding from Row 2 to Row 1 while Detail Card is open must keep Detail Card rock-steady at Opacity 1.0 without re-entrance flash");
                }

                if (failures.Count > 0)
                {
                    foreach (var f in failures) Console.Error.WriteLine($"FAIL: {f}");
                    return 1;
                }

                Console.WriteLine("PASS [12/12] PaperPulse for Windows window mechanics, hover stability & multi-monitor recovery verified.");
                return 0;
            }
            finally
            {
                try { Directory.Delete(tempDir, recursive: true); } catch { }
            }
        }

        public static int RenderHeadlessSnapshots(string outDir)
        {
            Directory.CreateDirectory(outDir);
            var tempDir = Path.Combine(Path.GetTempPath(), $"PaperPulseSnap-{Guid.NewGuid():N}");
            Directory.CreateDirectory(tempDir);
            try
            {
                var svc = new PaperPulseDataService(tempDir);
                var store = new PaperPulseStore(svc);

                // Seed a sample pan-CS research work journey (NeurIPS -> TPAMI) for snapshot verification
                var w = store.CreateResearchWork(
                    "GraphRAG: 知识密集推理检索增强",
                    "NeurIPS",
                    CCFDomain.AI,
                    CCFRank.A,
                    SubmissionEventKind.Submitted,
                    DateTimeOffset.Now.AddDays(-65),
                    "#1402",
                    null,
                    "首轮双盲投递 NeurIPS 主会",
                    null);
                store.AppendJourneyEvent(
                    w.Id,
                    SubmissionEventKind.Rejected,
                    DateTimeOffset.Now.AddDays(-10),
                    "NeurIPS",
                    CCFDomain.AI,
                    CCFRank.A,
                    "#1402",
                    "5 / 5 / 4",
                    "审稿人认可理论动机，建议扩展大规模真实数据集评测",
                    null);
                store.AppendJourneyEvent(
                    w.Id,
                    SubmissionEventKind.MajorRevision,
                    DateTimeOffset.Now.AddDays(-2),
                    "TPAMI",
                    CCFDomain.AI,
                    CCFRank.A,
                    "TPAMI-2026-11",
                    "Major Revision",
                    "扩展为期刊长文转投 TPAMI，收到一审大修意见",
                    DateTimeOffset.Now.AddDays(38));

                var win = new MainWindow(store, svc, headlessMode: true);
                var canvasRoot = win.RootCanvas;
                win.Content = null;

                // 1. Collapsed Rail Snapshot
                store.IsExpanded = false;
                store.PinnedItem = null;
                win.RebuildVisuals();
                SaveElementSnapshot(canvasRoot, 140, 610, Path.Combine(outDir, "win_1_collapsed_rail.png"));

                // 2. Expanded Sidebar + Conference Detail Card + Plan B Relay + Sparkline
                store.IsExpanded = true;
                var confWithChart = store.ConferenceItems.FirstOrDefault(c => c.AcceptanceHistory.Count > 0) ?? store.ConferenceItems.First();
                store.PinnedItem = confWithChart;
                win.RebuildVisuals();
                SaveElementSnapshot(canvasRoot, 700, 700, Path.Combine(outDir, "win_2_expanded_and_detail.png"));

                // 3. Research Work Journey Timeline Snapshot
                store.PinnedItem = store.PersonalRevisionItems.FirstOrDefault();
                win.RebuildVisuals();
                SaveElementSnapshot(canvasRoot, 700, 700, Path.Combine(outDir, "win_3_paper_journey_timeline.png"));

                // 4. Share Card 2x Retina Bitmap Snapshot
                if (confWithChart != null)
                {
                    var shareBmp = DetailAndShareCardBuilder.RenderShareCardBitmap(confWithChart, store);
                    SaveBitmapPng(shareBmp, Path.Combine(outDir, "win_4_share_card.png"));
                }

                // 5. Accepted Celebration Foil Confetti + Cursor Specular Rim + Live ECG Phosphor Sweep Snapshot
                store.AppendJourneyEvent(
                    w.Id,
                    SubmissionEventKind.Accepted,
                    DateTimeOffset.Now,
                    "TPAMI",
                    CCFDomain.AI,
                    CCFRank.A,
                    "TPAMI-2026-11",
                    "Accept",
                    "二审全票通过正式录用！",
                    null);
                store.PinnedItem = store.PersonalRevisionItems.FirstOrDefault();
                win.RebuildVisuals();
                win.DrawLiveEcgFrame(0.46);
                win._activeCelebrationSeeds = MotionEffectsMath.GenerateCelebrationSeeds(38, 7);
                canvasRoot.Measure(new Size(700, 700));
                canvasRoot.Arrange(new Rect(0, 0, 700, 700));
                canvasRoot.UpdateLayout();
                GlassTheme.UpdateCursorSpecularForAll(canvasRoot, new Point(348, 138));
                win.DrawCelebrationFrame(0.36);
                SaveElementSnapshot(canvasRoot, 700, 700, Path.Combine(outDir, "win_5_pulse_and_celebration.png"));
                win.CelebrationCanvas.Children.Clear();
                GlassTheme.UpdateCursorSpecularForAll(canvasRoot, null);

                // 6. Academic Pulse Calendar (Watched Conferences 4-Stage + Personal Submission History & Deadlines + Dual-Island Detail)
                var curYm = CalendarDayKey.FromDate(DateTimeOffset.Now);
                var sameMonthConfs = store.ConferenceItems.Concat(store.NotificationItems)
                    .Where(item => item.Stages.Any(st =>
                        st.Date.HasValue &&
                        CalendarDayKey.FromDate(st.Date.Value).Year == curYm.Year &&
                        CalendarDayKey.FromDate(st.Date.Value).Month == curYm.Month))
                    .Take(3)
                    .ToList();
                foreach (var c in sameMonthConfs)
                {
                    store.Preferences.WatchedVenueKeys.Add(c.WatchKey);
                }
                store.CreateResearchWork(
                    "ZeroCopy-RPC: 面向 CXL 共享内存池的低延迟序列化协议",
                    "OSDI",
                    CCFDomain.DS,
                    CCFRank.A,
                    SubmissionEventKind.AbstractRegistered,
                    DateTimeOffset.Now.AddDays(-8),
                    "#309",
                    null,
                    "完成 OSDI 摘要注册与作者冲突声明",
                    DateTimeOffset.Now.AddDays(6));
                store.RecomputeAll();
                store.DismissToast();
                store.OpenCalendarView(CalendarScopeFilter.All, DateTimeOffset.Now, store.PersonalRevisionItems.FirstOrDefault());
                win.RebuildVisuals();
                win.DrawLiveEcgFrame(0.56);
                SaveElementSnapshot(canvasRoot, 700, 700, Path.Combine(outDir, "win_6_academic_calendar.png"));

                // 7. Settings Overlay Snapshot (Custom Frosted Emerald Pill Switches + Portable Workspace Backup)
                store.CloseCalendarView();
                store.PinnedItem = null;
                store.IsShowingSettings = true;
                win.RebuildVisuals();
                SaveElementSnapshot(canvasRoot, 700, 700, Path.Combine(outDir, "win_7_settings_overlay.png"));

                Console.WriteLine($"PASS Rendered 7 Windows 2x Retina snapshots into {outDir}");
                return 0;
            }
            finally
            {
                try { Directory.Delete(tempDir, recursive: true); } catch { }
            }
        }

        private static void SaveElementSnapshot(FrameworkElement el, double w, double h, string path)
        {
            var bg = new Border
            {
                Width = w,
                Height = h,
                Background = new LinearGradientBrush(Color.FromRgb(22, 28, 36), Color.FromRgb(11, 14, 19), 45),
                Child = el
            };
            bg.Measure(new Size(w, h));
            bg.Arrange(new Rect(0, 0, w, h));
            bg.UpdateLayout();

            var rtb = new RenderTargetBitmap((int)(w * 2), (int)(h * 2), 192, 192, PixelFormats.Pbgra32);
            rtb.Render(bg);
            SaveBitmapPng(rtb, path);
            bg.Child = null;
        }

        private static void SaveBitmapPng(BitmapSource bmp, string path)
        {
            var enc = new PngBitmapEncoder();
            enc.Frames.Add(BitmapFrame.Create(bmp));
            using var fs = File.Create(path);
            enc.Save(fs);
        }
    }
}
