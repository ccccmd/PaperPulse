using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;

namespace PaperPulse.Windows.Views
{
    public static class DetailAndShareCardBuilder
    {
        public static FrameworkElement BuildFloatingDetailCard(
            TrackedDisplayItem item,
            PaperPulseStore store,
            int? hoveredChartYear,
            Action<int?> onHoverChartYear,
            Action onRequestRebuild,
            Action<string, string>? onBalloonNotify,
            bool isStaticShareRender = false,
            bool animateEntrance = false,
            bool flipDetailToLeft = true,
            bool animateChartInPlace = false)
        {
            var isSprinting = store.IsSprinting(item);
            var rim = isSprinting ? GlassTheme.LockAmberColor : GlassTheme.EmeraldColor;
            var runEntranceAnim = animateEntrance && !isStaticShareRender && store.Preferences.EnableDynamicEffects;
            var runChartAnim = (animateEntrance || animateChartInPlace) && !isStaticShareRender && store.Preferences.EnableDynamicEffects;

            var rootStack = new StackPanel
            {
                Width = 288,
                Orientation = Orientation.Vertical
            };

            // 1. Header
            rootStack.Children.Add(BuildCardHeader(item, store, isStaticShareRender, onRequestRebuild));

            // 2. Hero Countdown (Stage-2 focus unblur & rolling odometer only on initial card entrance; rock-steady during in-place row skimming!)
            var hero = BuildHeroCountdown(item, store, isStaticShareRender, onRequestRebuild, runEntranceAnim);
            hero.Margin = new Thickness(0, 11, 0, 0);
            rootStack.Children.Add(hero);

            // 3. Hard Abstract Lock Warning (96h) + +-5d Deadline Collision Radar
            if (DeadlineTimeEngine.HasHardAbstractLockWarning(item, store.Now))
            {
                var lockBox = BuildHardAbstractLockCallout();
                lockBox.Margin = new Thickness(0, 10, 0, 0);
                rootStack.Children.Add(lockBox);
            }

            if (!isStaticShareRender)
            {
                var collisions = store.DeadlineCollisions(item);
                if (collisions.Count > 0)
                {
                    var colBox = BuildDeadlineCollisionCallout(collisions, store, onRequestRebuild);
                    colBox.Margin = new Thickness(0, 9, 0, 0);
                    rootStack.Children.Add(colBox);
                }
            }

            // 4. 4-Stage Conference Lifecycle Track
            if (item.Stages.Count > 0)
            {
                var track = BuildLifecycleTrack(item, store, isStaticShareRender, onRequestRebuild);
                track.Margin = new Thickness(0, 10, 0, 0);
                rootStack.Children.Add(track);
            }

            // 5. 5-Year Acceptance Sparkline OR Submission Journey Timeline OR Journal Block
            if (item.AcceptanceHistory.Count > 0)
            {
                var chart = BuildAcceptanceSparklineChart(
                    item,
                    hoveredChartYear,
                    onHoverChartYear,
                    isStaticShareRender,
                    runChartAnim,
                    inPlaceGlideOnly: animateChartInPlace && !animateEntrance);
                chart.Margin = new Thickness(0, 10, 0, 0);
                rootStack.Children.Add(chart);
            }
            else if (item.WorkProject != null)
            {
                var journey = BuildWorkJourneyTimeline(item, item.WorkProject, store, isStaticShareRender, onRequestRebuild);
                journey.Margin = new Thickness(0, 10, 0, 0);
                rootStack.Children.Add(journey);
            }
            else if (item.Category == TrackedCategory.CoreJournal || item.Category == TrackedCategory.SpecialIssueAndJF)
            {
                var jBlock = BuildJournalDetailsBlock(item, store, isStaticShareRender, onRequestRebuild);
                jBlock.Margin = new Thickness(0, 10, 0, 0);
                rootStack.Children.Add(jBlock);
            }

            // 6. Plan B Resubmission Relay Strip
            var relayInfo = store.RelayRecommendations(item);
            if (relayInfo.Relays.Count > 0)
            {
                var relayStrip = BuildResubmissionRelayStrip(relayInfo.AnchorLabel, relayInfo.Relays, store, isStaticShareRender, onRequestRebuild);
                relayStrip.Margin = new Thickness(0, 10, 0, 0);
                rootStack.Children.Add(relayStrip);
            }

            // 7. Quick linkage from Conference / Special Issue card to Personal Research Work Journey
            if (!isStaticShareRender &&
                (item.Category == TrackedCategory.ConferenceSubmission || item.Category == TrackedCategory.SpecialIssueAndJF))
            {
                var linkText = new TextBlock
                {
                    Text = store.ResearchWorks.Count == 0 ? "⊕ 新建工作并投递此会议/特刊" : "⊕ 投递 / 将已有工作转投至此",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush,
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Margin = new Thickness(0, 9, 0, 0)
                };
                linkText.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.OpenQuickAddRevision(item);
                    onRequestRebuild();
                };
                rootStack.Children.Add(linkText);
            }

            // Divider
            rootStack.Children.Add(new Border
            {
                Height = 1,
                Background = GlassTheme.WhiteAlpha(0.10),
                Margin = new Thickness(0, 11, 0, 10)
            });

            // 8. Footer
            if (isStaticShareRender)
            {
                rootStack.Children.Add(BuildShareWatermarkFooter(item));
            }
            else
            {
                rootStack.Children.Add(BuildActionFooter(item, store, onRequestRebuild, onBalloonNotify));
            }

            var padded = new Border
            {
                Padding = new Thickness(15),
                Width = 318,
                Child = rootStack
            };

            var island = GlassTheme.CreateGlassIsland(
                padded,
                cornerRadius: 18,
                darkness: Math.Min(0.68, store.Preferences.GlassDarkness + 0.11),
                accentRim: rim,
                registerOptics: !isStaticShareRender);

            if (runEntranceAnim)
            {
                var quintOut = new QuinticEase { EasingMode = EasingMode.EaseOut };
                var scale = new ScaleTransform(0.965, 0.965);
                var translate = new TranslateTransform(flipDetailToLeft ? 13.0 : -13.0, 0.0);
                var tg = new TransformGroup();
                tg.Children.Add(scale);
                tg.Children.Add(translate);

                island.RenderTransformOrigin = new Point(flipDetailToLeft ? 1.0 : 0.0, 0.18);
                island.RenderTransform = tg;
                island.Opacity = 0.0;

                island.BeginAnimation(UIElement.OpacityProperty,
                    new DoubleAnimation(0.0, 1.0, TimeSpan.FromMilliseconds(210)) { EasingFunction = quintOut });
                scale.BeginAnimation(ScaleTransform.ScaleXProperty,
                    new DoubleAnimation(0.965, 1.0, TimeSpan.FromMilliseconds(260)) { EasingFunction = quintOut });
                scale.BeginAnimation(ScaleTransform.ScaleYProperty,
                    new DoubleAnimation(0.965, 1.0, TimeSpan.FromMilliseconds(260)) { EasingFunction = quintOut });
                translate.BeginAnimation(TranslateTransform.XProperty,
                    new DoubleAnimation(flipDetailToLeft ? 13.0 : -13.0, 0.0, TimeSpan.FromMilliseconds(260)) { EasingFunction = quintOut });
            }

            return island;
        }

        private static UIElement BuildCardHeader(
            TrackedDisplayItem item,
            PaperPulseStore store,
            bool isStaticShareRender,
            Action onRequestRebuild)
        {
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var iconBox = new Border
            {
                Width = 30,
                Height = 30,
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.16),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.44),
                BorderThickness = new Thickness(0.85),
                Margin = new Thickness(0, 0, 9, 0),
                VerticalAlignment = VerticalAlignment.Top,
                Child = new TextBlock
                {
                    Text = item.MilestoneKind.Glyph(),
                    FontSize = 13,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.EmeraldBrush,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            Grid.SetColumn(iconBox, 0);
            grid.Children.Add(iconBox);

            var midStack = new StackPanel { Orientation = Orientation.Vertical };
            var titleRow = new WrapPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleRow.Children.Add(new TextBlock
            {
                Text = item.Abbr + (!string.IsNullOrWhiteSpace(item.YearLabel) ? $" {item.YearLabel}" : ""),
                FontFamily = GlassTheme.UiFont,
                FontSize = 14.5,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                Margin = new Thickness(0, 0, 5, 0),
                VerticalAlignment = VerticalAlignment.Center
            });

            var rankBadge = GlassTheme.CreateRankBadge(item.Rank);
            rankBadge.Margin = new Thickness(0, 0, 5, 0);
            titleRow.Children.Add(rankBadge);

            if (!string.IsNullOrWhiteSpace(item.CoreRank))
            {
                titleRow.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = GlassTheme.WhiteAlpha(0.09),
                    Padding = new Thickness(5, 1.2, 5, 1.5),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = $"CORE {item.CoreRank}",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.TextSecondaryBrush
                    }
                });
            }
            midStack.Children.Add(titleRow);

            // Privacy Shield respected identically in live view AND clipboard share card!
            var maskPersonal = store.IsPrivacyMaskActive && item.Category == TrackedCategory.PersonalRevision;
            midStack.Children.Add(new TextBlock
            {
                Text = maskPersonal ? "🔒 在投稿件（组会隐私保护开启中）" : item.FullName,
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.8,
                Foreground = GlassTheme.TextSecondaryBrush,
                TextWrapping = TextWrapping.Wrap,
                MaxHeight = 32,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 2, 0, 0)
            });

            Grid.SetColumn(midStack, 1);
            grid.Children.Add(midStack);

            if (!isStaticShareRender && store.PinnedItem?.Id == item.Id)
            {
                var closeBtn = new Border
                {
                    Width = 21,
                    Height = 21,
                    CornerRadius = new CornerRadius(10.5),
                    Background = GlassTheme.WhiteAlpha(0.09),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    VerticalAlignment = VerticalAlignment.Top,
                    Margin = new Thickness(6, 0, 0, 0),
                    ToolTip = "关闭固定详情卡",
                    Child = new TextBlock
                    {
                        Text = "✕",
                        FontSize = 9.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = GlassTheme.TextMutedBrush,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                closeBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.PinnedItem = null;
                    store.HoveredItem = null;
                    onRequestRebuild();
                };
                Grid.SetColumn(closeBtn, 2);
                grid.Children.Add(closeBtn);
            }

            return grid;
        }

        private static FrameworkElement BuildHeroCountdown(
            TrackedDisplayItem item,
            PaperPulseStore store,
            bool isStaticShareRender,
            Action onRequestRebuild,
            bool animateReveal = false)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };

            if (item.TargetDate is { } target)
            {
                var hero = DeadlineTimeEngine.FormatHeroCountdown(target, store.Now);
                var urgent = DeadlineTimeEngine.IsUrgent(target, store.Now);
                var row = new DockPanel { LastChildFill = false };

                var pillColor = urgent ? GlassTheme.UrgentCoralColor : GlassTheme.EmeraldColor;
                var pillBrush = urgent ? GlassTheme.UrgentCoralBrush : GlassTheme.EmeraldBrush;
                var pill = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = GlassTheme.AlphaBrush(pillColor, 0.16),
                    Padding = new Thickness(7.5, 2.5, 7.5, 2.5),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = item.WorkProject?.CurrentStatusText ?? item.MilestoneKind.Label(),
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Bold,
                        Foreground = pillBrush
                    }
                };
                DockPanel.SetDock(pill, Dock.Right);
                row.Children.Add(pill);

                var numRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Bottom };
                var primaryTb = new TextBlock
                {
                    Text = hero.Primary,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 31,
                    FontWeight = FontWeights.Bold,
                    Foreground = urgent ? GlassTheme.UrgentCoralBrush : Brushes.White,
                    Margin = new Thickness(0, 0, 5, 0)
                };
                numRow.Children.Add(primaryTb);

                if (animateReveal && int.TryParse(hero.Primary, out var targetVal) && targetVal > 0)
                {
                    primaryTb.Text = "0";
                    var startTick = Environment.TickCount64;
                    var rollTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
                    rollTimer.Tick += (_, _) =>
                    {
                        var elapsedMs = Environment.TickCount64 - startTick;
                        if (elapsedMs < 35) return;
                        var t = Math.Min(1.0, (elapsedMs - 35.0) / 270.0);
                        var eased = MotionEffectsMath.EaseOutExpo(t);
                        primaryTb.Text = ((int)Math.Round(targetVal * eased)).ToString();
                        if (t >= 1.0)
                        {
                            primaryTb.Text = hero.Primary;
                            rollTimer.Stop();
                        }
                    };
                    rollTimer.Start();
                    primaryTb.Unloaded += (_, _) => rollTimer.Stop();
                }
                if (!string.IsNullOrEmpty(hero.Unit))
                {
                    numRow.Children.Add(new TextBlock
                    {
                        Text = hero.Unit,
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 14,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.TextPrimaryBrush,
                        VerticalAlignment = VerticalAlignment.Bottom,
                        Margin = new Thickness(0, 0, 0, 5)
                    });
                }
                row.Children.Add(numRow);
                stack.Children.Add(row);

                if (item.WorkProject != null)
                {
                    var ddlRow = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 2, 0, 0) };
                    if (!isStaticShareRender)
                    {
                        var calBtn = CreateMiniCalendarJumpPill("📅 月历", "在学术脉搏日历中定位此截止日期", () =>
                        {
                            store.OpenCalendarView(CalendarScopeFilter.PersonalSubmissions, target, item);
                            onRequestRebuild();
                        });
                        DockPanel.SetDock(calBtn, Dock.Right);
                        ddlRow.Children.Add(calBtn);
                    }
                    ddlRow.Children.Add(new TextBlock
                    {
                        Text = $"截止 {DeadlineTimeEngine.FormatLocalDeadline(target)} · 历时 {item.WorkProject.ElapsedDays(store.Now)} 天",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.6,
                        Foreground = GlassTheme.TextSecondaryBrush,
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    stack.Children.Add(ddlRow);
                }
                else
                {
                    var tzLabel = DeadlineTimeEngine.LocalTimeZoneLabel(target);
                    var tzRow = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 2, 0, 0) };
                    if (!isStaticShareRender)
                    {
                        var calBtn = CreateMiniCalendarJumpPill("📅 月历", "在学术脉搏日历中定位此截稿/放榜日期", () =>
                        {
                            store.OpenCalendarView(CalendarScopeFilter.All, target, item);
                            onRequestRebuild();
                        });
                        DockPanel.SetDock(calBtn, Dock.Right);
                        tzRow.Children.Add(calBtn);
                    }
                    tzRow.Children.Add(new TextBlock
                    {
                        Text = $"{tzLabel} {DeadlineTimeEngine.FormatLocalDeadline(target)} · 原始 {item.RawTimezone ?? "AoE"}",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.5,
                        Foreground = GlassTheme.TextSecondaryBrush,
                        TextTrimming = TextTrimming.CharacterEllipsis,
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    stack.Children.Add(tzRow);

                    if (!string.IsNullOrWhiteSpace(item.RoundComment) &&
                        (item.Category == TrackedCategory.ConferenceSubmission || item.Category == TrackedCategory.NotificationAndRebuttal))
                    {
                        stack.Children.Add(new TextBlock
                        {
                            Text = $"轮次说明：{item.RoundComment}",
                            FontFamily = GlassTheme.UiFont,
                            FontSize = 10.0,
                            Foreground = GlassTheme.EmeraldBrush,
                            TextTrimming = TextTrimming.CharacterEllipsis,
                            Margin = new Thickness(0, 2, 0, 0)
                        });
                    }
                }

                if (!string.IsNullOrWhiteSpace(item.Place))
                {
                    var placeText = !string.IsNullOrWhiteSpace(item.DateRangeText)
                        ? $"📍 {item.Place} · {item.DateRangeText}"
                        : $"📍 {item.Place}";
                    stack.Children.Add(new TextBlock
                    {
                        Text = placeText,
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.2,
                        Foreground = GlassTheme.TextMutedBrush,
                        TextTrimming = TextTrimming.CharacterEllipsis,
                        Margin = new Thickness(0, 3, 0, 0)
                    });
                }
            }
            else if (item.WorkProject != null)
            {
                var row = new DockPanel { LastChildFill = false };
                var elapsedBadge = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.15),
                    Padding = new Thickness(7, 2.5, 7, 2.5),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = $"历时 {item.WorkProject.ElapsedDays(store.Now)} 天",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.EmeraldBrush
                    }
                };
                DockPanel.SetDock(elapsedBadge, Dock.Right);
                row.Children.Add(elapsedBadge);

                row.Children.Add(new TextBlock
                {
                    Text = item.WorkProject.IsAccepted ? "论文已正式录用" : item.WorkProject.CurrentStatusText,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 20,
                    FontWeight = FontWeights.Bold,
                    Foreground = item.WorkProject.IsAccepted ? GlassTheme.EmeraldBrush : Brushes.White
                });
                stack.Children.Add(row);

                stack.Children.Add(new TextBlock
                {
                    Text = $"流转轨迹：{item.WorkProject.VenueTrailSummary} · 已记录 {item.WorkProject.Events.Count} 个里程碑",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    Foreground = GlassTheme.TextSecondaryBrush,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    Margin = new Thickness(0, 3, 0, 0)
                });
            }
            else
            {
                var row = new DockPanel { LastChildFill = false };
                var domBadge = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.15),
                    Padding = new Thickness(7, 2.5, 7, 2.5),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = item.Domain.ShortName(),
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.EmeraldBrush
                    }
                };
                DockPanel.SetDock(domBadge, Dock.Right);
                row.Children.Add(domBadge);

                row.Children.Add(new TextBlock
                {
                    Text = "常年滚动投稿",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 20,
                    FontWeight = FontWeights.Bold,
                    Foreground = Brushes.White
                });
                stack.Children.Add(row);

                stack.Children.Add(new TextBlock
                {
                    Text = item.CycleNote ?? "全年开放常规投稿，可关注特刊或 Journal-First 通道",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    Foreground = GlassTheme.TextSecondaryBrush,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 3, 0, 0)
                });
            }

            if (animateReveal)
            {
                var blur = new BlurEffect { Radius = 3.5 };
                stack.Effect = blur;
                stack.Opacity = 0.36;
                var fadeAnim = new DoubleAnimation(0.36, 1.0, TimeSpan.FromMilliseconds(220))
                {
                    BeginTime = TimeSpan.FromMilliseconds(45),
                    EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
                };
                var blurAnim = new DoubleAnimation(3.5, 0.0, TimeSpan.FromMilliseconds(220))
                {
                    BeginTime = TimeSpan.FromMilliseconds(45),
                    EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
                };
                blurAnim.Completed += (_, _) => stack.Effect = null;
                stack.BeginAnimation(UIElement.OpacityProperty, fadeAnim);
                blur.BeginAnimation(BlurEffect.RadiusProperty, blurAnim);
            }

            return stack;
        }

        private static FrameworkElement BuildHardAbstractLockCallout()
        {
            return new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.14),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.45),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(8, 6.5, 8, 6.5),
                Child = new TextBlock
                {
                    Text = "🔒 硬前置摘要锁：须在摘要截止前完成题目与作者占坑，否则无法投递全文",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = GlassTheme.TextPrimaryBrush,
                    TextWrapping = TextWrapping.Wrap
                }
            };
        }

        private static FrameworkElement BuildDeadlineCollisionCallout(
            System.Collections.Generic.IReadOnlyList<DeadlineCollisionAlert> alerts,
            PaperPulseStore store,
            Action onRequestRebuild)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };
            stack.Children.Add(new TextBlock
            {
                Text = "⚡ 截稿撞期雷达 (±5 天内多重死线预警)",
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.8,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.LockAmberBrush,
                Margin = new Thickness(0, 0, 0, 4)
            });

            foreach (var alert in alerts)
            {
                var capturedId = alert.OtherItemId;
                var row = new DockPanel
                {
                    LastChildFill = true,
                    Background = Brushes.Transparent,
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Margin = new Thickness(0, 1.5, 0, 1.5)
                };
                var arrow = new TextBlock
                {
                    Text = "›",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.TextMutedBrush,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(4, 0, 0, 0)
                };
                DockPanel.SetDock(arrow, Dock.Right);
                row.Children.Add(arrow);

                var rb = GlassTheme.CreateRankBadge(alert.OtherRank);
                rb.Margin = new Thickness(0, 0, 5, 0);
                DockPanel.SetDock(rb, Dock.Left);
                row.Children.Add(rb);

                row.Children.Add(new TextBlock
                {
                    Text = alert.SummaryText,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.9,
                    FontWeight = FontWeights.Medium,
                    Foreground = GlassTheme.TextPrimaryBrush,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                });

                row.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.FocusDisplayItemById(capturedId);
                    onRequestRebuild();
                };
                stack.Children.Add(row);
            }

            return new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.11),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.38),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(8, 6.5, 8, 6.5),
                Child = stack
            };
        }

        private static Border CreateMiniCalendarJumpPill(string label, string tooltip, Action onClick)
        {
            var b = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14),
                Padding = new Thickness(5.5, 1.5, 5.5, 1.8),
                Margin = new Thickness(4, 0, 0, 0),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = tooltip,
                Child = new TextBlock
                {
                    Text = label,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.2,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        private static FrameworkElement BuildLifecycleTrack(
            TrackedDisplayItem item,
            PaperPulseStore store,
            bool isStaticShareRender,
            Action onRequestRebuild)
        {
            var grid = new Grid();
            for (var i = 0; i < item.Stages.Count; i++)
            {
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            }

            for (var idx = 0; idx < item.Stages.Count; idx++)
            {
                var st = item.Stages[idx];
                var clickable = !isStaticShareRender && st.Date.HasValue;
                var colStack = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Background = Brushes.Transparent,
                    Cursor = clickable ? Cursors.Hand : Cursors.Arrow,
                    Tag = clickable ? "Interactive" : null,
                    ToolTip = clickable ? $"点击在学术脉搏日历中定位「{st.Label}」日期" : null
                };

                var topRow = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
                topRow.Children.Add(new Ellipse
                {
                    Width = 6.5,
                    Height = 6.5,
                    Fill = st.IsCurrent
                        ? GlassTheme.EmeraldBrush
                        : (st.IsCompleted ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.48) : GlassTheme.WhiteAlpha(0.22)),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 3.5, 0)
                });
                topRow.Children.Add(new TextBlock
                {
                    Text = st.Label,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = st.IsCurrent ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = st.IsCurrent
                        ? GlassTheme.EmeraldBrush
                        : (st.IsCompleted ? GlassTheme.TextMutedBrush : GlassTheme.TextSecondaryBrush)
                });
                colStack.Children.Add(topRow);

                if (st.Date.HasValue)
                {
                    colStack.Children.Add(new TextBlock
                    {
                        Text = st.Date.Value.ToLocalTime().ToString("MM/dd"),
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 9.5,
                        Foreground = st.IsCurrent ? GlassTheme.TextPrimaryBrush : GlassTheme.TextMutedBrush,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        Margin = new Thickness(0, 2, 0, 0)
                    });

                    if (clickable)
                    {
                        var capturedDate = st.Date.Value;
                        colStack.MouseLeftButtonUp += (_, e) =>
                        {
                            e.Handled = true;
                            store.OpenCalendarView(CalendarScopeFilter.All, capturedDate, item);
                            onRequestRebuild();
                        };
                    }
                }

                Grid.SetColumn(colStack, idx);
                grid.Children.Add(colStack);
            }

            return new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = GlassTheme.WhiteAlpha(0.05),
                Padding = new Thickness(6, 6.5, 6, 6.5),
                Child = grid
            };
        }

        private static FrameworkElement BuildAcceptanceSparklineChart(
            TrackedDisplayItem item,
            int? hoveredChartYear,
            Action<int?> onHoverChartYear,
            bool isStaticShareRender,
            bool animateDraw = false,
            bool inPlaceGlideOnly = false)
        {
            var points = item.AcceptanceHistory.TakeLast(6).ToList();
            var activeYear = hoveredChartYear ?? points.LastOrDefault()?.Year;
            var activePoint = points.FirstOrDefault(p => p.Year == activeYear) ?? points.LastOrDefault();

            var maxSub = Math.Max(1, points.Max(p => p.Submitted));
            var minRate = Math.Max(0.0, points.Min(p => p.Rate) - 0.05);
            var maxRate = Math.Min(1.0, points.Max(p => p.Rate) + 0.05);

            var outer = new StackPanel { Orientation = Orientation.Vertical };

            // Header row with white pill tooltip (updated in-place on bar hover without rebuilding Detail Card!)
            var hdr = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 7) };
            TextBlock? tooltipTextBlock = null;
            if (activePoint != null)
            {
                tooltipTextBlock = new TextBlock
                {
                    Text = $"{activePoint.Year} · {activePoint.RatePercentText} ({activePoint.Accepted}/{activePoint.Submitted})",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.BlackAlpha(0.88)
                };
                var pill = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = GlassTheme.WhiteAlpha(0.95),
                    Padding = new Thickness(7.5, 1.8, 7.5, 2.0),
                    Child = tooltipTextBlock
                };
                DockPanel.SetDock(pill, Dock.Right);
                hdr.Children.Add(pill);
            }
            hdr.Children.Add(new TextBlock
            {
                Text = "历年投稿 & 录用率",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.TextSecondaryBrush,
                VerticalAlignment = VerticalAlignment.Center
            });
            outer.Children.Add(hdr);

            const double chartW = 268.0;
            const double chartH = 86.0;
            const double barAreaH = chartH - 18.0;
            var count = Math.Max(1, points.Count);
            var slotW = chartW / count;
            var barW = Math.Min(23.0, slotW * 0.56);

            var canvas = new Canvas
            {
                Width = chartW,
                Height = chartH,
                Background = Brushes.Transparent
            };

            var selBarFill = new LinearGradientBrush(GlassTheme.EmeraldColor, GlassTheme.EmeraldDeepColor, 90);
            selBarFill.Freeze();
            var idleBarFill = new LinearGradientBrush(Color.FromArgb(36, 255, 255, 255), Color.FromArgb(18, 255, 255, 255), 90);
            idleBarFill.Freeze();

            var coords = new Point[points.Count];
            var barBorders = new Border[points.Count];
            var yrLabels = new TextBlock[points.Count];
            Ellipse? activeDot = null;
            var currentSelectedYear = activePoint?.Year;

            void SelectYearInPlace(int year)
            {
                if (currentSelectedYear == year) return;
                currentSelectedYear = year;
                var targetIdx = points.FindIndex(p => p.Year == year);
                if (targetIdx < 0) return;

                var targetPt = points[targetIdx];
                if (tooltipTextBlock != null)
                {
                    tooltipTextBlock.Text = $"{targetPt.Year} · {targetPt.RatePercentText} ({targetPt.Accepted}/{targetPt.Submitted})";
                }
                for (var i = 0; i < points.Count; i++)
                {
                    var sel = (i == targetIdx);
                    barBorders[i].Background = sel ? selBarFill : idleBarFill;
                    yrLabels[i].FontWeight = sel ? FontWeights.Bold : FontWeights.Medium;
                    yrLabels[i].Foreground = sel ? GlassTheme.TextPrimaryBrush : GlassTheme.TextMutedBrush;
                }
                if (activeDot != null)
                {
                    activeDot.BeginAnimation(UIElement.OpacityProperty, null);
                    activeDot.Opacity = 1.0;
                    Canvas.SetLeft(activeDot, coords[targetIdx].X - 3.75);
                    Canvas.SetTop(activeDot, coords[targetIdx].Y - 3.75);
                }
                onHoverChartYear(year);
            }

            for (var idx = 0; idx < points.Count; idx++)
            {
                var pt = points[idx];
                var isSel = pt.Year == activePoint?.Year;
                var ratio = Math.Max(0.20, (double)pt.Submitted / maxSub);
                var barH = barAreaH * ratio;
                var slotX = idx * slotW;
                var barX = slotX + (slotW - barW) * 0.5;
                var barY = barAreaH - barH;

                var barBorder = new Border
                {
                    Width = barW,
                    Height = barH,
                    CornerRadius = new CornerRadius(5.5),
                    Background = isSel ? selBarFill : idleBarFill,
                    RenderTransformOrigin = new Point(0.5, 1.0)
                };
                barBorders[idx] = barBorder;
                if (animateDraw)
                {
                    var startScale = inPlaceGlideOnly ? 0.45 : 0.06;
                    var durMs = inPlaceGlideOnly ? 210 : 350;
                    var delayMs = inPlaceGlideOnly ? (idx * 14) : (85 + idx * 28);
                    var barScale = new ScaleTransform(1.0, startScale);
                    barBorder.RenderTransform = barScale;
                    barScale.BeginAnimation(
                        ScaleTransform.ScaleYProperty,
                        new DoubleAnimation(startScale, 1.0, TimeSpan.FromMilliseconds(durMs))
                        {
                            BeginTime = TimeSpan.FromMilliseconds(delayMs),
                            EasingFunction = new QuinticEase { EasingMode = EasingMode.EaseOut }
                        });
                }
                Canvas.SetLeft(barBorder, barX);
                Canvas.SetTop(barBorder, barY);
                canvas.Children.Add(barBorder);

                var yrLabel = new TextBlock
                {
                    Text = $"'{pt.Year % 100:D2}",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = isSel ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = isSel ? GlassTheme.TextPrimaryBrush : GlassTheme.TextMutedBrush,
                    Width = slotW,
                    TextAlignment = TextAlignment.Center
                };
                yrLabels[idx] = yrLabel;
                Canvas.SetLeft(yrLabel, slotX);
                Canvas.SetTop(yrLabel, barAreaH + 3);
                canvas.Children.Add(yrLabel);

                // Interactive hover zone per year bar (updates chart in-place with zero Detail Card rebuild!)
                if (!isStaticShareRender)
                {
                    var hitZone = new Border
                    {
                        Width = slotW,
                        Height = chartH,
                        Background = GlassTheme.WhiteAlpha(0.002),
                        Cursor = Cursors.Hand,
                        Tag = "Interactive"
                    };
                    var capturedYear = pt.Year;
                    hitZone.MouseEnter += (_, _) => SelectYearInPlace(capturedYear);
                    Canvas.SetLeft(hitZone, slotX);
                    Canvas.SetTop(hitZone, 0);
                    canvas.Children.Add(hitZone);
                }

                var norm = (pt.Rate - minRate) / Math.Max(0.05, maxRate - minRate);
                coords[idx] = new Point(slotX + slotW * 0.5, barAreaH * (0.82 - 0.62 * norm));
            }

            // Smooth Cubic Bezier Emerald Acceptance Trend Curve
            if (points.Count >= 2)
            {
                var fig = new PathFigure { StartPoint = coords[0], IsClosed = false, IsFilled = false };
                for (var i = 1; i < coords.Length; i++)
                {
                    var prev = coords[i - 1];
                    var cur = coords[i];
                    var midX = (prev.X + cur.X) * 0.5;
                    fig.Segments.Add(new BezierSegment(
                        new Point(midX, prev.Y),
                        new Point(midX, cur.Y),
                        cur,
                        isStroked: true));
                }
                var geom = new PathGeometry();
                geom.Figures.Add(fig);

                var curvePath = new System.Windows.Shapes.Path
                {
                    Data = geom,
                    Stroke = GlassTheme.EmeraldBrush,
                    StrokeThickness = 2.1,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round,
                    IsHitTestVisible = false,
                    Effect = new DropShadowEffect
                    {
                        Color = GlassTheme.EmeraldColor,
                        BlurRadius = 6,
                        ShadowDepth = 1,
                        Opacity = 0.6
                    }
                };
                canvas.Children.Add(curvePath);

                if (animateDraw && !inPlaceGlideOnly)
                {
                    var clipGeom = new RectangleGeometry(new Rect(0, -12, 0, chartH + 24));
                    curvePath.Clip = clipGeom;
                    clipGeom.BeginAnimation(
                        RectangleGeometry.RectProperty,
                        new RectAnimation(
                            new Rect(0, -12, 0, chartH + 24),
                            new Rect(0, -12, chartW + 8, chartH + 24),
                            TimeSpan.FromMilliseconds(440))
                        {
                            BeginTime = TimeSpan.FromMilliseconds(85),
                            EasingFunction = new QuinticEase { EasingMode = EasingMode.EaseOut }
                        });

                    // Riding white-emerald laser spark tip along Bezier curve
                    var laserTip = new Ellipse
                    {
                        Width = 7.0,
                        Height = 7.0,
                        Fill = Brushes.White,
                        Opacity = 0.0,
                        IsHitTestVisible = false,
                        Effect = new DropShadowEffect
                        {
                            Color = GlassTheme.EmeraldColor,
                            BlurRadius = 8,
                            ShadowDepth = 0,
                            Opacity = 0.95
                        }
                    };
                    Canvas.SetLeft(laserTip, coords[0].X - 3.5);
                    Canvas.SetTop(laserTip, coords[0].Y - 3.5);
                    canvas.Children.Add(laserTip);

                    var tupleCoords = coords.Select(pt => (pt.X, pt.Y)).ToArray();
                    var tipStart = Environment.TickCount64;
                    var tipTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
                    tipTimer.Tick += (_, _) =>
                    {
                        var el = Environment.TickCount64 - tipStart;
                        if (el < 85) return;
                        var p = Math.Min(1.0, (el - 85.0) / 440.0);
                        var eased = MotionEffectsMath.EaseOutQuint(p);
                        if (p >= 0.985)
                        {
                            laserTip.Opacity = 0.0;
                            tipTimer.Stop();
                            return;
                        }
                        var (tx, ty) = MotionEffectsMath.SparklineBezierPoint(tupleCoords, eased);
                        Canvas.SetLeft(laserTip, tx - 3.5);
                        Canvas.SetTop(laserTip, ty - 3.5);
                        laserTip.Opacity = 1.0;
                    };
                    tipTimer.Start();
                    canvas.Unloaded += (_, _) => tipTimer.Stop();
                }

                var selIdx = points.FindIndex(p => p.Year == activePoint?.Year);
                if (selIdx >= 0)
                {
                    var waitForLaser = animateDraw && !inPlaceGlideOnly;
                    activeDot = new Ellipse
                    {
                        Width = 7.5,
                        Height = 7.5,
                        Fill = Brushes.White,
                        Stroke = GlassTheme.EmeraldDeepBrush,
                        StrokeThickness = 2,
                        IsHitTestVisible = false,
                        Opacity = waitForLaser ? 0.0 : 1.0
                    };
                    Canvas.SetLeft(activeDot, coords[selIdx].X - 3.75);
                    Canvas.SetTop(activeDot, coords[selIdx].Y - 3.75);
                    canvas.Children.Add(activeDot);

                    if (waitForLaser)
                    {
                        activeDot.BeginAnimation(
                            UIElement.OpacityProperty,
                            new DoubleAnimation(0.0, 1.0, TimeSpan.FromMilliseconds(140))
                            {
                                BeginTime = TimeSpan.FromMilliseconds(430)
                            });
                    }
                }
            }

            outer.Children.Add(canvas);

            return new Border
            {
                CornerRadius = new CornerRadius(12),
                Background = GlassTheme.BlackAlpha(0.24),
                BorderBrush = GlassTheme.WhiteAlpha(0.10),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(9.5),
                Child = outer
            };
        }

        private static FrameworkElement BuildResubmissionRelayStrip(
            string anchorLabel,
            System.Collections.Generic.IReadOnlyList<RelayRecommendation> relays,
            PaperPulseStore store,
            bool isStaticShareRender,
            Action onRequestRebuild)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };
            stack.Children.Add(new TextBlock
            {
                Text = $"⑂ Plan B 无缝转投接力 · {anchorLabel}",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.TextSecondaryBrush,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 0, 0, 5)
            });

            var chipPanel = new WrapPanel { Orientation = Orientation.Horizontal };
            foreach (var relay in relays)
            {
                var chipRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var rb = GlassTheme.CreateRankBadge(relay.Rank);
                rb.Margin = new Thickness(0, 0, 4.5, 0);
                chipRow.Children.Add(rb);

                chipRow.Children.Add(new TextBlock
                {
                    Text = relay.Abbr,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.TextPrimaryBrush,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 4.5, 0)
                });
                chipRow.Children.Add(new TextBlock
                {
                    Text = relay.GapTagText,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = GlassTheme.EmeraldBrush,
                    VerticalAlignment = VerticalAlignment.Center
                });

                var chip = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = GlassTheme.WhiteAlpha(0.06),
                    BorderBrush = GlassTheme.WhiteAlpha(0.14),
                    BorderThickness = new Thickness(0.8),
                    Padding = new Thickness(7.5, 4, 7.5, 4),
                    Margin = new Thickness(0, 0, 5, 4),
                    Cursor = isStaticShareRender ? Cursors.Arrow : Cursors.Hand,
                    Tag = isStaticShareRender ? null : "Interactive",
                    Child = chipRow
                };

                if (!isStaticShareRender)
                {
                    var captured = relay;
                    chip.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        store.JumpToRelayTarget(captured);
                        onRequestRebuild();
                    };
                }
                chipPanel.Children.Add(chip);
            }

            stack.Children.Add(chipPanel);
            return stack;
        }

        private static FrameworkElement BuildJournalDetailsBlock(
            TrackedDisplayItem item,
            PaperPulseStore store,
            bool isStaticShareRender,
            Action onRequestRebuild)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };

            var metaRow = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 6) };
            metaRow.Children.Add(new TextBlock
            {
                Text = !string.IsNullOrWhiteSpace(item.Publisher) ? $"🏢 {item.Publisher}" : item.Domain.ShortName(),
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.5,
                Foreground = GlassTheme.TextSecondaryBrush
            });

            var domTxt = new TextBlock
            {
                Text = item.Domain.ShortName(),
                FontFamily = GlassTheme.UiFont,
                FontSize = 10,
                Foreground = GlassTheme.TextMutedBrush
            };
            DockPanel.SetDock(domTxt, Dock.Right);
            metaRow.Children.Add(domTxt);
            stack.Children.Add(metaRow);

            if (!string.IsNullOrWhiteSpace(item.JournalFirstNote))
            {
                stack.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.11),
                    Padding = new Thickness(8, 6.5, 8, 6.5),
                    Margin = new Thickness(0, 0, 0, 6),
                    Child = new TextBlock
                    {
                        Text = $"⑂ {item.JournalFirstNote}",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.4,
                        Foreground = GlassTheme.TextPrimaryBrush,
                        TextWrapping = TextWrapping.Wrap
                    }
                });
            }

            if (item.OpenSpecialIssues.Count > 0 && item.Category == TrackedCategory.CoreJournal)
            {
                var siList = new StackPanel { Orientation = Orientation.Vertical };
                siList.Children.Add(new TextBlock
                {
                    Text = "当前开放特刊征稿 (Special Issues)",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush,
                    Margin = new Thickness(0, 0, 0, 4)
                });
                foreach (var si in item.OpenSpecialIssues.Take(3))
                {
                    var row = new DockPanel { Margin = new Thickness(0, 2, 0, 2), Cursor = Cursors.Hand, Tag = "Interactive" };
                    var dtTxt = new TextBlock
                    {
                        Text = si.Deadline.Length >= 10 ? si.Deadline.Substring(0, 10) : si.Deadline,
                        FontFamily = GlassTheme.MonoFont,
                        FontSize = 9.5,
                        Foreground = GlassTheme.EmeraldBrush,
                        Margin = new Thickness(6, 0, 0, 0)
                    };
                    DockPanel.SetDock(dtTxt, Dock.Right);
                    row.Children.Add(dtTxt);
                    row.Children.Add(new TextBlock
                    {
                        Text = $"• {si.Title}",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.2,
                        Foreground = GlassTheme.TextPrimaryBrush,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    var url = si.Url;
                    row.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        OpenUrl(url);
                    };
                    siList.Children.Add(row);
                }

                stack.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = GlassTheme.WhiteAlpha(0.05),
                    Padding = new Thickness(7.5),
                    Margin = new Thickness(0, 0, 0, 6),
                    Child = siList
                });
            }

            if (!isStaticShareRender)
            {
                var btn = new TextBlock
                {
                    Text = "⊕ 记录本刊在投 / Revision 返修截止日",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush,
                    Cursor = Cursors.Hand,
                    Tag = "Interactive"
                };
                btn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.OpenQuickAddRevision(item);
                    onRequestRebuild();
                };
                stack.Children.Add(btn);
            }

            return stack;
        }

        private static FrameworkElement BuildWorkJourneyTimeline(
            TrackedDisplayItem item,
            ResearchWorkProject work,
            PaperPulseStore store,
            bool isStaticShareRender,
            Action onRequestRebuild)
        {
            var maskPersonal = store.IsPrivacyMaskActive;
            var displayEvents = work.ChronologicalEvents.AsEnumerable().Reverse().ToList();
            var needsScroll = displayEvents.Count >= 4 && !isStaticShareRender;
            var outer = new StackPanel { Orientation = Orientation.Vertical };

            var hdr = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 7) };
            var stepBadge = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Child = new TextBlock
                {
                    Text = $"{displayEvents.Count} 步",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.EmeraldBrush
                }
            };
            DockPanel.SetDock(stepBadge, Dock.Right);
            hdr.Children.Add(stepBadge);

            if (!isStaticShareRender)
            {
                var calJump = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = GlassTheme.AlphaBrush(GlassTheme.RankCCyanColor, 0.15),
                    Padding = new Thickness(6, 1.5, 6, 1.5),
                    Margin = new Thickness(0, 0, 4, 0),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    ToolTip = "在学术脉搏日历中查看本工作的全部投稿轨迹节点",
                    Child = new TextBlock
                    {
                        Text = "📅 投稿日历",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 9.2,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.RankCCyanBrush
                    }
                };
                calJump.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    var focus = work.NextDeadline ?? work.LatestEvent?.Timestamp ?? store.Now;
                    store.OpenCalendarView(CalendarScopeFilter.PersonalSubmissions, focus, item);
                    onRequestRebuild();
                };
                DockPanel.SetDock(calJump, Dock.Right);
                hdr.Children.Add(calJump);
            }
            hdr.Children.Add(new TextBlock
            {
                Text = $"投稿轨迹 · {work.VenueTrailSummary}",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.TextSecondaryBrush,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            outer.Children.Add(hdr);

            var listStack = new StackPanel { Orientation = Orientation.Vertical };
            for (var idx = 0; idx < displayEvents.Count; idx++)
            {
                var ev = displayEvents[idx];
                var isBottomRow = idx == displayEvents.Count - 1;
                var isLatestMilestone = idx == 0 && displayEvents.Count > 1;
                var nodeBrush = EventKindBrush(ev.Kind);

                var rowGrid = new Grid { Margin = new Thickness(0, 0, 0, isBottomRow ? 2 : 8) };
                rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
                rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                UIElement nodeVisual;
                if (ev.Kind == SubmissionEventKind.Accepted)
                {
                    var accGrid = new Grid
                    {
                        Width = 15,
                        Height = 15,
                        VerticalAlignment = VerticalAlignment.Top,
                        Margin = new Thickness(-3, 0, 0, 0)
                    };
                    accGrid.Children.Add(new Ellipse
                    {
                        Width = 15,
                        Height = 15,
                        Stroke = GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, 0.72),
                        StrokeThickness = 1.2,
                        Effect = new DropShadowEffect
                        {
                            Color = GlassTheme.RankAGoldColor,
                            BlurRadius = 6,
                            ShadowDepth = 0,
                            Opacity = 0.75
                        }
                    });
                    accGrid.Children.Add(new Ellipse
                    {
                        Width = 9,
                        Height = 9,
                        Fill = nodeBrush,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    nodeVisual = accGrid;
                }
                else
                {
                    nodeVisual = new Ellipse
                    {
                        Width = 9,
                        Height = 9,
                        Fill = nodeBrush,
                        VerticalAlignment = VerticalAlignment.Top,
                        Margin = new Thickness(0, 3, 0, 0)
                    };
                }
                Grid.SetColumn(nodeVisual, 0);
                rowGrid.Children.Add(nodeVisual);

                var rightCol = new StackPanel { Orientation = Orientation.Vertical };
                var topLine = new DockPanel { LastChildFill = false };

                if (displayEvents.Count > 1 && !isStaticShareRender)
                {
                    var delTxt = new TextBlock
                    {
                        Text = "✕",
                        FontSize = 8.5,
                        Foreground = GlassTheme.TextMutedBrush,
                        Cursor = Cursors.Hand,
                        Tag = "Interactive",
                        Margin = new Thickness(5, 0, 0, 0),
                        VerticalAlignment = VerticalAlignment.Center,
                        ToolTip = "移除此条记录（可按 Ctrl+Z 撤销）"
                    };
                    var capturedEvId = ev.Id;
                    delTxt.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        store.DeleteJourneyEvent(work.Id, capturedEvId);
                        onRequestRebuild();
                    };
                    DockPanel.SetDock(delTxt, Dock.Right);
                    topLine.Children.Add(delTxt);
                }

                var dateTxt = new TextBlock
                {
                    Text = ev.Timestamp.ToLocalTime().ToString("yy/MM/dd"),
                    FontFamily = GlassTheme.MonoFont,
                    FontSize = 9.2,
                    Foreground = GlassTheme.TextMutedBrush,
                    VerticalAlignment = VerticalAlignment.Center,
                    Cursor = isStaticShareRender ? Cursors.Arrow : Cursors.Hand,
                    Tag = isStaticShareRender ? null : "Interactive",
                    ToolTip = isStaticShareRender ? null : "点击在日历中定位此投稿节点日期"
                };
                if (!isStaticShareRender)
                {
                    var capturedTs = ev.Timestamp;
                    dateTxt.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        store.OpenCalendarView(CalendarScopeFilter.PersonalSubmissions, capturedTs, item);
                        onRequestRebuild();
                    };
                }
                DockPanel.SetDock(dateTxt, Dock.Right);
                topLine.Children.Add(dateTxt);

                var leftMeta = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var rb = GlassTheme.CreateRankBadge(ev.Rank);
                rb.Margin = new Thickness(0, 0, 4, 0);
                leftMeta.Children.Add(rb);
                leftMeta.Children.Add(new TextBlock
                {
                    Text = $"{ev.VenueAbbr} ",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.TextPrimaryBrush
                });
                leftMeta.Children.Add(new TextBlock
                {
                    Text = ev.Kind.Label(),
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.1,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = nodeBrush
                });
                if (isLatestMilestone)
                {
                    leftMeta.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(5),
                        Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.16),
                        Padding = new Thickness(4, 0.6, 4, 0.8),
                        Margin = new Thickness(4, 0, 0, 0),
                        VerticalAlignment = VerticalAlignment.Center,
                        Child = new TextBlock
                        {
                            Text = "当前",
                            FontFamily = GlassTheme.UiFont,
                            FontSize = 8.2,
                            FontWeight = FontWeights.Bold,
                            Foreground = GlassTheme.EmeraldBrush
                        }
                    });
                }
                topLine.Children.Add(leftMeta);
                rightCol.Children.Add(topLine);

                if (!maskPersonal)
                {
                    if (!string.IsNullOrWhiteSpace(ev.ManuscriptId) || !string.IsNullOrWhiteSpace(ev.ReviewScores))
                    {
                        var metaChips = new WrapPanel { Margin = new Thickness(0, 3, 0, 0) };
                        if (!string.IsNullOrWhiteSpace(ev.ManuscriptId))
                        {
                            metaChips.Children.Add(new Border
                            {
                                CornerRadius = new CornerRadius(4),
                                Background = GlassTheme.WhiteAlpha(0.06),
                                Padding = new Thickness(5, 1, 5, 1),
                                Margin = new Thickness(0, 0, 4, 0),
                                Child = new TextBlock
                                {
                                    Text = $"稿号 {ev.ManuscriptId}",
                                    FontFamily = GlassTheme.MonoFont,
                                    FontSize = 9.2,
                                    Foreground = GlassTheme.TextSecondaryBrush
                                }
                            });
                        }
                        if (!string.IsNullOrWhiteSpace(ev.ReviewScores))
                        {
                            metaChips.Children.Add(new Border
                            {
                                CornerRadius = new CornerRadius(4),
                                Background = GlassTheme.AlphaBrush(GlassTheme.LockAmberColor, 0.14),
                                Padding = new Thickness(5, 1, 5, 1),
                                Child = new TextBlock
                                {
                                    Text = $"审稿 {ev.ReviewScores}",
                                    FontFamily = GlassTheme.UiFont,
                                    FontSize = 9.2,
                                    FontWeight = FontWeights.SemiBold,
                                    Foreground = GlassTheme.LockAmberBrush
                                }
                            });
                        }
                        rightCol.Children.Add(metaChips);
                    }

                    if (!string.IsNullOrWhiteSpace(ev.Note))
                    {
                        rightCol.Children.Add(new TextBlock
                        {
                            Text = ev.Note,
                            FontFamily = GlassTheme.UiFont,
                            FontSize = 10,
                            Foreground = GlassTheme.TextSecondaryBrush,
                            TextWrapping = TextWrapping.Wrap,
                            Margin = new Thickness(0, 2, 0, 0)
                        });
                    }
                }

                Grid.SetColumn(rightCol, 1);
                rowGrid.Children.Add(rightCol);
                listStack.Children.Add(rowGrid);
            }

            var timelineBox = new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = GlassTheme.BlackAlpha(0.26),
                BorderBrush = GlassTheme.WhiteAlpha(0.09),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(9),
                Child = needsScroll
                    ? new ScrollViewer
                    {
                        MaxHeight = 208,
                        VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
                        Content = listStack
                    }
                    : listStack
            };
            outer.Children.Add(timelineBox);

            if (!isStaticShareRender)
            {
                var btnRow = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 8, 0, 0) };

                var addStepBtn = new Border
                {
                    CornerRadius = new CornerRadius(12),
                    Background = GlassTheme.EmeraldBrush,
                    Padding = new Thickness(9.5, 5, 9.5, 5),
                    Margin = new Thickness(0, 0, 5, 0),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Child = new TextBlock
                    {
                        Text = "⊕ 记新进展 / 转投",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.3,
                        FontWeight = FontWeights.Bold,
                        Foreground = GlassTheme.DarkBadgeFgBrush
                    }
                };
                addStepBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.OpenQuickAddRevision(appendToWorkId: work.Id);
                    onRequestRebuild();
                };
                btnRow.Children.Add(addStepBtn);

                var editMetaBtn = new Border
                {
                    CornerRadius = new CornerRadius(12),
                    Background = GlassTheme.WhiteAlpha(0.08),
                    Padding = new Thickness(8, 5, 8, 5),
                    Margin = new Thickness(0, 0, 5, 0),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    ToolTip = "修改工作标题、当前目标刊物或待办截止日期",
                    Child = new TextBlock
                    {
                        Text = "✎ 编辑",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.2,
                        FontWeight = FontWeights.Medium,
                        Foreground = GlassTheme.TextPrimaryBrush
                    }
                };
                editMetaBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.OpenEditWorkMetadata(work.Id);
                    onRequestRebuild();
                };
                btnRow.Children.Add(editMetaBtn);

                var archBtn = new Border
                {
                    CornerRadius = new CornerRadius(12),
                    Background = work.IsArchived ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.16) : GlassTheme.WhiteAlpha(0.08),
                    Padding = new Thickness(8, 5, 8, 5),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Child = new TextBlock
                    {
                        Text = work.IsArchived ? "恢复" : "归档",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 10.2,
                        FontWeight = FontWeights.Medium,
                        Foreground = work.IsArchived ? GlassTheme.EmeraldBrush : GlassTheme.TextSecondaryBrush
                    }
                };
                archBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.ToggleWorkArchived(work.Id);
                    onRequestRebuild();
                };
                btnRow.Children.Add(archBtn);

                var trashBtn = new Border
                {
                    Width = 26,
                    Height = 26,
                    CornerRadius = new CornerRadius(13),
                    Background = GlassTheme.AlphaBrush(GlassTheme.UrgentCoralColor, 0.14),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    ToolTip = "删除该工作档案（支持 6 秒内一键撤销或按 Ctrl+Z 恢复）",
                    Child = new TextBlock
                    {
                        Text = "🗑",
                        FontSize = 10.5,
                        Foreground = GlassTheme.UrgentCoralBrush,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                trashBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.DeleteResearchWork(work.Id);
                    onRequestRebuild();
                };
                DockPanel.SetDock(trashBtn, Dock.Right);
                btnRow.Children.Add(trashBtn);

                outer.Children.Add(btnRow);
            }

            return outer;
        }

        private static SolidColorBrush EventKindBrush(SubmissionEventKind kind) => kind switch
        {
            SubmissionEventKind.Accepted or SubmissionEventKind.CameraReady => GlassTheme.EmeraldBrush,
            SubmissionEventKind.MajorRevision or SubmissionEventKind.MinorRevision => GlassTheme.LockAmberBrush,
            SubmissionEventKind.Rejected or SubmissionEventKind.Withdrawn => GlassTheme.RankCCyanBrush,
            SubmissionEventKind.Submitted or SubmissionEventKind.RebuttalSubmitted or SubmissionEventKind.RevisionSubmitted => GlassTheme.TextPrimaryBrush,
            _ => GlassTheme.TextSecondaryBrush
        };

        private static FrameworkElement BuildActionFooter(
            TrackedDisplayItem item,
            PaperPulseStore store,
            Action onRequestRebuild,
            Action<string, string>? onBalloonNotify)
        {
            var isSprinting = store.IsSprinting(item);
            var row = new DockPanel { LastChildFill = false };

            var webBtn = CreateActionBtn("↗ 官网", true, GlassTheme.EmeraldColor, () => OpenUrl(item.CfpLink ?? item.Link));
            DockPanel.SetDock(webBtn, Dock.Right);
            row.Children.Add(webBtn);

            if (item.Category != TrackedCategory.PersonalRevision)
            {
                var watched = store.IsWatched(item);
                var watchBtn = CreateActionBtn(watched ? "★ 已关注" : "☆ 关注", watched, GlassTheme.EmeraldColor, () =>
                {
                    store.ToggleWatch(item);
                    onRequestRebuild();
                });
                watchBtn.Margin = new Thickness(0, 0, 4, 0);
                row.Children.Add(watchBtn);
            }

            if (item.TargetDate != null)
            {
                var sprintBtn = CreateActionBtn(isSprinting ? "🔥 冲刺中" : "🔥 冲刺", isSprinting, GlassTheme.LockAmberColor, () =>
                {
                    store.ToggleActiveSprint(item);
                    onRequestRebuild();
                });
                sprintBtn.Margin = new Thickness(0, 0, 4, 0);
                row.Children.Add(sprintBtn);

                var calBtn = CreateActionBtn("📅 日历", false, GlassTheme.EmeraldColor, () => ExportSingleItemIcs(item, store));
                calBtn.Margin = new Thickness(0, 0, 4, 0);
                row.Children.Add(calBtn);
            }

            var shareBtn = CreateActionBtn("📷 分享", false, GlassTheme.EmeraldColor, () =>
            {
                CopyShareCardToClipboard(item, store);
                onRequestRebuild();
            });
            row.Children.Add(shareBtn);

            return row;
        }

        private static Border CreateActionBtn(string title, bool highlighted, Color tint, Action onClick)
        {
            var brush = GlassTheme.CreateFrozenBrush(tint);
            var b = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = highlighted ? GlassTheme.AlphaBrush(tint, 0.16) : GlassTheme.WhiteAlpha(0.07),
                BorderBrush = highlighted ? GlassTheme.AlphaBrush(tint, 0.46) : GlassTheme.WhiteAlpha(0.14),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(6.5, 4.5, 6.5, 4.5),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = title,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.0,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = highlighted ? brush : GlassTheme.TextPrimaryBrush
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        private static FrameworkElement BuildShareWatermarkFooter(TrackedDisplayItem item)
        {
            var row = new DockPanel { LastChildFill = false };
            var domTxt = new TextBlock
            {
                Text = item.Domain.ShortName(),
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.5,
                Foreground = GlassTheme.TextMutedBrush,
                VerticalAlignment = VerticalAlignment.Center
            };
            DockPanel.SetDock(domTxt, Dock.Right);
            row.Children.Add(domTxt);

            row.Children.Add(new TextBlock
            {
                Text = "⚡ PaperPulse · Windows 学术截稿与投稿脉搏",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.TextSecondaryBrush,
                VerticalAlignment = VerticalAlignment.Center
            });
            return row;
        }

        public static void CopyShareCardToClipboard(TrackedDisplayItem item, PaperPulseStore store)
        {
            try
            {
                var bmp = RenderShareCardBitmap(item, store);
                Clipboard.SetImage(bmp);
                store.ShowToast("高清分享图已复制，可直接 Ctrl+V 发至微信/飞书");
            }
            catch
            {
                store.ShowToast("复制分享图失败，请重试");
            }
        }

        public static BitmapSource RenderShareCardBitmap(TrackedDisplayItem item, PaperPulseStore store)
        {
            var card = BuildFloatingDetailCard(
                item,
                store,
                hoveredChartYear: null,
                onHoverChartYear: _ => { },
                onRequestRebuild: () => { },
                onBalloonNotify: null,
                isStaticShareRender: true);

            var bgGrad = new LinearGradientBrush(
                Color.FromRgb(36, 24, 15),
                Color.FromRgb(14, 15, 19),
                45);
            bgGrad.Freeze();

            var wrapper = new Border
            {
                Background = bgGrad,
                Padding = new Thickness(22),
                Child = card
            };

            wrapper.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            var desired = wrapper.DesiredSize;
            var w = Math.Max(362, desired.Width);
            var h = Math.Max(260, desired.Height);
            wrapper.Arrange(new Rect(0, 0, w, h));
            wrapper.UpdateLayout();

            // Render at 2x Retina DPI (192 DPI)
            var pxW = (int)Math.Ceiling(w * 2.0);
            var pxH = (int)Math.Ceiling(h * 2.0);
            var rtb = new RenderTargetBitmap(pxW, pxH, 192, 192, PixelFormats.Pbgra32);
            rtb.Render(wrapper);
            rtb.Freeze();
            return rtb;
        }

        public static void ExportSingleItemIcs(TrackedDisplayItem item, PaperPulseStore store)
        {
            var ics = CalendarExportService.GenerateIcs(new[] { item });
            var dlg = new SaveFileDialog
            {
                FileName = $"{item.Abbr}-{item.MilestoneKind}.ics",
                Filter = "iCalendar 日历文件 (*.ics)|*.ics"
            };
            if (dlg.ShowDialog() == true)
            {
                File.WriteAllText(dlg.FileName, ics, Encoding.UTF8);
                store.ShowToast($"已保存 {System.IO.Path.GetFileName(dlg.FileName)}");
            }
        }

        public static void OpenUrl(string? url)
        {
            if (string.IsNullOrWhiteSpace(url)) return;
            if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) return;
            if (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps) return;
            try
            {
                Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
            }
            catch { }
        }
    }
}
