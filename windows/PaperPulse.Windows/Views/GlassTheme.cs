using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using PaperPulse.Core.Models;

namespace PaperPulse.Windows.Views
{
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
        public static readonly SolidColorBrush TextSecondaryBrush = CreateFrozenBrush(Color.FromArgb(184, 255, 255, 255));
        public static readonly SolidColorBrush TextMutedBrush = CreateFrozenBrush(Color.FromArgb(124, 255, 255, 255));
        public static readonly SolidColorBrush DarkBadgeFgBrush = CreateFrozenBrush(Color.FromRgb(10, 36, 16));

        public static readonly FontFamily UiFont = new FontFamily("Segoe UI Variable Display, Microsoft YaHei UI, Segoe UI");
        public static readonly FontFamily MonoFont = new FontFamily("Cascadia Mono, Consolas, Segoe UI");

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
        /// Creates a floating frosted smoked-glass island container matching the macOS BehindWindow glass aesthetic.
        /// Because WPF AllowsTransparency passes mouse clicks through Transparent regions automatically,
        /// only these islands capture mouse interactions!
        /// </summary>
        public static Border CreateGlassIsland(
            UIElement child,
            double cornerRadius = 20,
            double darkness = 0.46,
            Color? accentRim = null)
        {
            var rimColor = accentRim ?? EmeraldColor;
            // Effective smoked obsidian fill (ensures >= 4.5:1 contrast over white webpages/PDFs on Windows desktops)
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
                    BlurRadius = 18,
                    ShadowDepth = 6,
                    Direction = 270,
                    Opacity = 0.34
                },
                Child = child
            };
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
    }
}
