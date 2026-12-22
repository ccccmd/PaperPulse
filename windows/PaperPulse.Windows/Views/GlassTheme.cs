using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using PaperPulse.Core.Models;

namespace PaperPulse.Windows.Views
{
    public sealed class TrackedGlassIslandOptics
    {
        public Border RootIsland { get; init; } = null!;
        public Border SurfaceSheen { get; init; } = null!;
        public RadialGradientBrush SurfaceSheenBrush { get; init; } = null!;
        public Border RimSpotlight { get; init; } = null!;
        public RadialGradientBrush RimSpotlightBrush { get; init; } = null!;
        public Border IgnitionFill { get; init; } = null!;
        public Border IgnitionRim { get; init; } = null!;
        public LinearGradientBrush IgnitionRimBrush { get; init; } = null!;
        public RotateTransform IgnitionRotate { get; init; } = null!;
    }

    public static class GlassTheme
    {
        public static readonly Color EmeraldColor = Color.FromRgb(126, 231, 135);     // #7EE787
        public static readonly Color EmeraldDeepColor = Color.FromRgb(46, 160, 67);   // #2EA043
        public static readonly Color RankAGoldColor = Color.FromRgb(245, 185, 95);    // #F5B95F
        public static readonly Color RankBEmeraldColor = Color.FromRgb(126, 231, 135);// #7EE787
        public static readonly Color RankCCyanColor = Color.FromRgb(121, 192, 255);   // #79C0FF
        public static readonly Color UrgentCoralColor = Color.FromRgb(255, 126, 111); // #FF7E6F
        public static readonly Color LockAmberColor = Color.FromRgb(252, 195, 72);    // #FCC348

        public static readonly SolidColorBrush EmeraldBrush = CreateFrozenBrush(EmeraldColor);
        public static readonly SolidColorBrush EmeraldDeepBrush = CreateFrozenBrush(EmeraldDeepColor);
        public static readonly SolidColorBrush RankAGoldBrush = CreateFrozenBrush(RankAGoldColor);
        public static readonly SolidColorBrush RankBEmeraldBrush = CreateFrozenBrush(RankBEmeraldColor);
        public static readonly SolidColorBrush RankCCyanBrush = CreateFrozenBrush(RankCCyanColor);
        public static readonly SolidColorBrush UrgentCoralBrush = CreateFrozenBrush(UrgentCoralColor);
        public static readonly SolidColorBrush LockAmberBrush = CreateFrozenBrush(LockAmberColor);

        public static readonly SolidColorBrush TextPrimaryBrush = CreateFrozenBrush(Color.FromArgb(247, 255, 255, 255));
        public static readonly SolidColorBrush TextSecondaryBrush = CreateFrozenBrush(Color.FromArgb(199, 255, 255, 255));
        public static readonly SolidColorBrush TextMutedBrush = CreateFrozenBrush(Color.FromArgb(153, 255, 255, 255));
        public static readonly SolidColorBrush DarkBadgeFgBrush = CreateFrozenBrush(Color.FromRgb(10, 36, 16));

        public static readonly FontFamily UiFont = new FontFamily("Segoe UI Variable Display, Microsoft YaHei UI, Segoe UI, Segoe UI Emoji");
        public static readonly FontFamily MonoFont = new FontFamily("Cascadia Mono, Consolas, Segoe UI, Segoe UI Emoji");

        public static List<TrackedGlassIslandOptics> ActiveIslands { get; } = new List<TrackedGlassIslandOptics>();

        public static void ClearTrackedIslands() => ActiveIslands.Clear();

        public static SolidColorBrush CreateFrozenBrush(Color c)
        {
            var b = new SolidColorBrush(c);
            b.Freeze();
            return b;
        }

        public static Color RankColor(CCFRank rank) => rank switch
        {
            CCFRank.A => RankAGoldColor,
            CCFRank.B => RankBEmeraldColor,
            CCFRank.C => RankCCyanColor,
            _ => Color.FromArgb(180, 255, 255, 255)
        };

        public static SolidColorBrush RankBrush(CCFRank rank) => rank switch
        {
            CCFRank.A => RankAGoldBrush,
            CCFRank.B => RankBEmeraldBrush,
            CCFRank.C => RankCCyanBrush,
            _ => TextSecondaryBrush
        };

        public static SolidColorBrush AlphaBrush(Color baseColor, double opacity)
        {
            var a = (byte)Math.Clamp((int)Math.Round(opacity * 255.0), 0, 255);
            return CreateFrozenBrush(Color.FromArgb(a, baseColor.R, baseColor.G, baseColor.B));
        }

        public static SolidColorBrush WhiteAlpha(double opacity) =>
            AlphaBrush(Colors.White, opacity);

        public static SolidColorBrush BlackAlpha(double opacity) =>
            AlphaBrush(Colors.Black, opacity);

        /// <summary>
        /// Creates a floating frosted smoked-glass island container with GPU-accelerated
        /// cursor-tracked specular rim refraction and 360-degree sprint ignition sweep overlays.
        /// </summary>
        public static Border CreateGlassIsland(
            UIElement child,
            double cornerRadius = 20,
            double darkness = 0.46,
            Color? accentRim = null,
            bool registerOptics = true)
        {
            var rimColor = accentRim ?? EmeraldColor;
            var baseAlpha = Math.Clamp(0.46 + darkness * 0.50, 0.52, 0.94);

            var bgGrad = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0),
                EndPoint = new Point(1, 1)
            };
            bgGrad.GradientStops.Add(new GradientStop(
                Color.FromArgb((byte)(baseAlpha * 255), 26, 30, 35), 0.0));
            bgGrad.GradientStops.Add(new GradientStop(
                Color.FromArgb((byte)(Math.Min(0.97, baseAlpha + 0.05) * 255), 14, 16, 20), 0.55));
            bgGrad.GradientStops.Add(new GradientStop(
                Color.FromArgb((byte)(Math.Min(0.98, baseAlpha + 0.07) * 255), 11, 13, 16), 1.0));
            bgGrad.Freeze();

            var borderGrad = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0),
                EndPoint = new Point(1, 1)
            };
            borderGrad.GradientStops.Add(new GradientStop(Color.FromArgb(108, 255, 255, 255), 0.0));
            borderGrad.GradientStops.Add(new GradientStop(Color.FromArgb(40, 255, 255, 255), 0.38));
            borderGrad.GradientStops.Add(new GradientStop(Color.FromArgb(20, 255, 255, 255), 0.72));
            borderGrad.GradientStops.Add(new GradientStop(Color.FromArgb(78, rimColor.R, rimColor.G, rimColor.B), 1.0));
            borderGrad.Freeze();

            if (!registerOptics)
            {
                return new Border
                {
                    CornerRadius = new CornerRadius(cornerRadius),
                    Background = bgGrad,
                    BorderBrush = borderGrad,
                    BorderThickness = new Thickness(1.0),
                    SnapsToDevicePixels = true,
                    UseLayoutRounding = true,
                    Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        BlurRadius = 16,
                        ShadowDepth = 5,
                        Direction = 270,
                        Opacity = 0.34
                    },
                    Child = child
                };
            }

            // Mutable GPU RadialGradientBrushes for zero-allocation cursor specular foil sheen & cut-glass rim
            var sheenBrush = new RadialGradientBrush
            {
                MappingMode = BrushMappingMode.Absolute,
                RadiusX = 165,
                RadiusY = 165,
                Center = new Point(-300, -300),
                GradientOrigin = new Point(-300, -300)
            };
            sheenBrush.GradientStops.Add(new GradientStop(Color.FromArgb(28, rimColor.R, rimColor.G, rimColor.B), 0.0));
            sheenBrush.GradientStops.Add(new GradientStop(Color.FromArgb(12, 255, 255, 255), 0.45));
            sheenBrush.GradientStops.Add(new GradientStop(Color.FromArgb(0, 255, 255, 255), 1.0));

            var sheenBorder = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                Background = sheenBrush,
                Opacity = 0.0,
                IsHitTestVisible = false
            };

            var rimSpotBrush = new RadialGradientBrush
            {
                MappingMode = BrushMappingMode.Absolute,
                RadiusX = 132,
                RadiusY = 132,
                Center = new Point(-300, -300),
                GradientOrigin = new Point(-300, -300)
            };
            rimSpotBrush.GradientStops.Add(new GradientStop(Color.FromArgb(230, 255, 255, 255), 0.0));
            rimSpotBrush.GradientStops.Add(new GradientStop(Color.FromArgb(175, rimColor.R, rimColor.G, rimColor.B), 0.42));
            rimSpotBrush.GradientStops.Add(new GradientStop(Color.FromArgb(0, rimColor.R, rimColor.G, rimColor.B), 1.0));

            var rimSpotBorder = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                BorderBrush = rimSpotBrush,
                BorderThickness = new Thickness(1.45),
                Margin = new Thickness(-1.0),
                Opacity = 0.0,
                IsHitTestVisible = false
            };

            // Sprint Ignition / 5-of-5 Checklist All-Clear Rotating Comet Rim Sweep
            var ignRotate = new RotateTransform(0, 0.5, 0.5);
            var ignBrush = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0),
                EndPoint = new Point(1, 0),
                RelativeTransform = ignRotate
            };
            ignBrush.GradientStops.Add(new GradientStop(Color.FromArgb(0, 252, 195, 72), 0.0));
            ignBrush.GradientStops.Add(new GradientStop(Color.FromArgb(40, 252, 195, 72), 0.55));
            ignBrush.GradientStops.Add(new GradientStop(Color.FromArgb(235, 252, 195, 72), 0.88));
            ignBrush.GradientStops.Add(new GradientStop(Color.FromArgb(255, 255, 255, 255), 1.0));

            var ignFill = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                Background = AlphaBrush(LockAmberColor, 0.14),
                Opacity = 0.0,
                IsHitTestVisible = false
            };

            var ignRim = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                BorderBrush = ignBrush,
                BorderThickness = new Thickness(1.95),
                Margin = new Thickness(-1.0),
                Opacity = 0.0,
                IsHitTestVisible = false
            };

            var layered = new Grid();
            layered.Children.Add(sheenBorder);
            layered.Children.Add(ignFill);
            layered.Children.Add(child);
            layered.Children.Add(rimSpotBorder);
            layered.Children.Add(ignRim);

            var rootIsland = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                Background = bgGrad,
                BorderBrush = borderGrad,
                BorderThickness = new Thickness(1.0),
                SnapsToDevicePixels = true,
                UseLayoutRounding = true,
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    BlurRadius = 16,
                    ShadowDepth = 5,
                    Direction = 270,
                    Opacity = 0.34
                },
                Child = layered
            };

            ActiveIslands.Add(new TrackedGlassIslandOptics
            {
                RootIsland = rootIsland,
                SurfaceSheen = sheenBorder,
                SurfaceSheenBrush = sheenBrush,
                RimSpotlight = rimSpotBorder,
                RimSpotlightBrush = rimSpotBrush,
                IgnitionFill = ignFill,
                IgnitionRim = ignRim,
                IgnitionRimBrush = ignBrush,
                IgnitionRotate = ignRotate
            });

            return rootIsland;
        }

        public static void UpdateCursorSpecularForAll(Visual windowRoot, Point? cursorInWindowDip)
        {
            foreach (var opt in ActiveIslands)
            {
                if (cursorInWindowDip == null || !opt.RootIsland.IsVisible || opt.RootIsland.ActualWidth <= 1)
                {
                    opt.SurfaceSheen.Opacity = 0.0;
                    opt.RimSpotlight.Opacity = 0.0;
                    continue;
                }

                Point localPt;
                try
                {
                    localPt = windowRoot.TransformToDescendant(opt.RootIsland).Transform(cursorInWindowDip.Value);
                }
                catch
                {
                    opt.SurfaceSheen.Opacity = 0.0;
                    opt.RimSpotlight.Opacity = 0.0;
                    continue;
                }

                var rect = new Rect(-140, -140, opt.RootIsland.ActualWidth + 280, opt.RootIsland.ActualHeight + 280);
                if (!rect.Contains(localPt))
                {
                    opt.SurfaceSheen.Opacity = 0.0;
                    opt.RimSpotlight.Opacity = 0.0;
                    continue;
                }

                opt.SurfaceSheenBrush.Center = localPt;
                opt.SurfaceSheenBrush.GradientOrigin = localPt;
                opt.RimSpotlightBrush.Center = localPt;
                opt.RimSpotlightBrush.GradientOrigin = localPt;
                opt.SurfaceSheen.Opacity = 1.0;
                opt.RimSpotlight.Opacity = 1.0;
            }
        }

        public static void UpdateIgnitionSweepForAll(double? normalizedProgress, bool isEmeraldAllClear)
        {
            var beamColor = isEmeraldAllClear ? EmeraldColor : LockAmberColor;
            foreach (var opt in ActiveIslands)
            {
                if (normalizedProgress == null || normalizedProgress.Value < 0 || normalizedProgress.Value > 1.0)
                {
                    opt.IgnitionFill.Opacity = 0.0;
                    opt.IgnitionRim.Opacity = 0.0;
                    continue;
                }

                var p = normalizedProgress.Value;
                var eased = PaperPulse.Core.Services.MotionEffectsMath.EaseOutQuint(p);
                var fade = p < 0.65 ? 1.0 : Math.Max(0.0, 1.0 - (p - 0.65) / 0.35);

                if (opt.IgnitionRimBrush.GradientStops.Count >= 3)
                {
                    opt.IgnitionRimBrush.GradientStops[1].Color = Color.FromArgb(42, beamColor.R, beamColor.G, beamColor.B);
                    opt.IgnitionRimBrush.GradientStops[2].Color = Color.FromArgb(240, beamColor.R, beamColor.G, beamColor.B);
                }
                opt.IgnitionFill.Background = AlphaBrush(beamColor, 0.14);
                opt.IgnitionFill.Opacity = Math.Sin(p * Math.PI);
                opt.IgnitionRotate.Angle = eased * 360.0 - 90.0;
                opt.IgnitionRim.Opacity = fade;
            }
        }

        public static Border CreateRankBadge(CCFRank rank)
        {
            var c = RankColor(rank);
            return new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = AlphaBrush(c, 0.16),
                BorderBrush = AlphaBrush(c, 0.44),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(5.5, 1.2, 5.5, 1.5),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = rank == CCFRank.N ? "N" : rank.ToString(),
                    FontFamily = UiFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = RankBrush(rank)
                }
            };
        }

        public static Border CreateCountBadge(int count, bool urgent = false)
        {
            return new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = urgent ? UrgentCoralBrush : EmeraldBrush,
                Padding = new Thickness(5.5, 1.0, 5.5, 1.5),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = count.ToString(),
                    FontFamily = UiFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = urgent ? Brushes.White : DarkBadgeFgBrush
                }
            };
        }

        /// <summary>
        /// Custom frosted emerald optical pill switch matching macOS GlassPillSwitch 1:1 (replaces raw Win32 square CheckBoxes).
        /// </summary>
        public static Border CreatePillSwitch(
            string title,
            string? subtitle,
            bool isOn,
            Action<bool> onToggle)
        {
            var thumb = new Border
            {
                Width = 15,
                Height = 15,
                CornerRadius = new CornerRadius(7.5),
                Background = Brushes.White,
                HorizontalAlignment = isOn ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(1.8, 0, 1.8, 0),
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    BlurRadius = 3,
                    ShadowDepth = 1,
                    Opacity = 0.30
                }
            };

            var track = new Border
            {
                Width = 34,
                Height = 19,
                CornerRadius = new CornerRadius(9.5),
                Background = isOn ? AlphaBrush(EmeraldColor, 0.88) : WhiteAlpha(0.14),
                BorderBrush = isOn ? EmeraldBrush : WhiteAlpha(0.24),
                BorderThickness = new Thickness(0.85),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(10, 0, 0, 0),
                Child = thumb
            };

            var textCol = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center
            };
            textCol.Children.Add(new TextBlock
            {
                Text = title,
                FontFamily = UiFont,
                FontSize = 11.4,
                FontWeight = FontWeights.Medium,
                Foreground = TextPrimaryBrush,
                TextWrapping = TextWrapping.Wrap
            });
            if (!string.IsNullOrWhiteSpace(subtitle))
            {
                textCol.Children.Add(new TextBlock
                {
                    Text = subtitle,
                    FontFamily = UiFont,
                    FontSize = 9.8,
                    Foreground = TextMutedBrush,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 1.5, 0, 0)
                });
            }

            var dock = new DockPanel { LastChildFill = true };
            DockPanel.SetDock(track, Dock.Right);
            dock.Children.Add(track);
            dock.Children.Add(textCol);

            var wrapper = new Border
            {
                Background = Brushes.Transparent,
                Cursor = System.Windows.Input.Cursors.Hand,
                Tag = "Interactive",
                Child = dock
            };
            wrapper.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onToggle(!isOn);
            };
            return wrapper;
        }
    }
}
