using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;
using Shapes = System.Windows.Shapes;

namespace PaperPulse.Windows.Views
{
    public static class CalendarPulseBuilder
    {
        public static FrameworkElement BuildCalendarBody(
            PaperPulseStore store,
            Action onOpenPrefilledWorkForm,
            Action onClearChartHover,
            Action onRequestRebuild,
            bool animateTransitions = false)
        {
            var snap = store.CurrentCalendarSnapshot();
            var todayKey = CalendarDayKey.FromDate(store.Now);
            var isViewingTodayMonth = (snap.Year == todayKey.Year && snap.Month == todayKey.Month);

            var dock = new DockPanel
            {
                Margin = new Thickness(0, 7, 0, 0),
                LastChildFill = true
            };

            // 1. Top Scope Switcher (全部脉搏 | ★ 关注会议 | ✍️ 我的投稿) + ☰ 列表
            var scopeBar = BuildScopeAndModeBar(store, onRequestRebuild);
            DockPanel.SetDock(scopeBar, Dock.Top);
            dock.Children.Add(scopeBar);

            // 2. Month Stepper & Monthly Pulse Summary
            var monthBar = BuildMonthNavigationBar(store, snap, todayKey, isViewingTodayMonth, onRequestRebuild);
            monthBar.Margin = new Thickness(0, 7, 0, 0);
            DockPanel.SetDock(monthBar, Dock.Top);
            dock.Children.Add(monthBar);

            // 3. Preview Fallback Notice (when user hasn't starred any venue yet)
            if (snap.UsingPreviewFallback)
            {
                var fbBanner = BuildPreviewFallbackBanner();
                fbBanner.Margin = new Thickness(0, 6, 0, 0);
                DockPanel.SetDock(fbBanner, Dock.Top);
                dock.Children.Add(fbBanner);
            }

            // 4. 7-Column Weekday Header (一 .. 日)
            var weekHdr = BuildWeekdayHeaderRow();
            weekHdr.Margin = new Thickness(0, 7, 0, 3);
            DockPanel.SetDock(weekHdr, Dock.Top);
            dock.Children.Add(weekHdr);

            // 5. 6x7 Interactive Frosted-Glass Month Grid
            var grid = BuildMonthGrid(store, snap, onClearChartHover, onRequestRebuild);
            if (animateTransitions && store.Preferences.EnableDynamicEffects)
            {
                var slideOffset = store.CalendarSlideDirection >= 0 ? 10.0 : -10.0;
                var translate = new TranslateTransform(slideOffset, 0);
                grid.RenderTransform = translate;
                translate.BeginAnimation(
                    TranslateTransform.XProperty,
                    new DoubleAnimation(slideOffset, 0.0, TimeSpan.FromMilliseconds(180))
                    {
                        EasingFunction = new QuinticEase { EasingMode = EasingMode.EaseOut }
                    });
            }
            DockPanel.SetDock(grid, Dock.Top);
            dock.Children.Add(grid);

            // 6. Dual-Shape Legend + 1-Click Pre-Filled Date Milestone Trigger
            var legendBar = BuildLegendAndQuickLogBar(snap, onOpenPrefilledWorkForm);
            legendBar.Margin = new Thickness(0, 6, 0, 6);
            DockPanel.SetDock(legendBar, Dock.Top);
            dock.Children.Add(legendBar);

            // 7. Divider
            var divider = new Border
            {
                Height = 1,
                Background = GlassTheme.WhiteAlpha(0.09),
                Margin = new Thickness(0, 0, 0, 6)
            };
            DockPanel.SetDock(divider, Dock.Top);
            dock.Children.Add(divider);

            // 8. Scrollable Selected-Day & Monthly Chronological Agenda Stream
            var agendaScroll = BuildAgendaScrollSection(store, snap, onClearChartHover, onRequestRebuild);
            dock.Children.Add(agendaScroll);

            return dock;
        }

        private static FrameworkElement BuildScopeAndModeBar(PaperPulseStore store, Action onRequestRebuild)
        {
            var bar = new DockPanel { LastChildFill = false };

            var listBtn = new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = GlassTheme.WhiteAlpha(0.07),
                BorderBrush = GlassTheme.WhiteAlpha(0.14),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(8, 4, 8, 4.2),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = "返回手风琴分类列表视图 (Esc)",
                Child = new TextBlock
                {
                    Text = "☰ 列表",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.0,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.TextSecondaryBrush
                }
            };
            listBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                store.CloseCalendarView();
                onRequestRebuild();
            };
            DockPanel.SetDock(listBtn, Dock.Right);
            bar.Children.Add(listBtn);

            var scopesRow = new StackPanel { Orientation = Orientation.Horizontal };
            var scopes = new[]
            {
                (CalendarScopeFilter.All, "全部脉搏"),
                (CalendarScopeFilter.WatchedVenues, "★ 关注会议"),
                (CalendarScopeFilter.PersonalSubmissions, "✎ 我的投稿")
            };

            foreach (var (sc, label) in scopes)
            {
                var captured = sc;
                var active = store.CalendarScope == sc;
                var pill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = active ? GlassTheme.EmeraldBrush : Brushes.Transparent,
                    Padding = new Thickness(7.5, 3.8, 7.5, 4.0),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Child = new TextBlock
                    {
                        Text = label,
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 9.9,
                        FontWeight = active ? FontWeights.Bold : FontWeights.Medium,
                        Foreground = active ? GlassTheme.DarkBadgeFgBrush : GlassTheme.TextSecondaryBrush
                    }
                };
                pill.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.SetCalendarScope(captured);
                    onRequestRebuild();
                };
                scopesRow.Children.Add(pill);
            }

            var segmentedShell = new Border
            {
                CornerRadius = new CornerRadius(12),
                Background = GlassTheme.WhiteAlpha(0.06),
                BorderBrush = GlassTheme.WhiteAlpha(0.12),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(2),
                Child = scopesRow
            };
            bar.Children.Add(segmentedShell);

            return bar;
        }

        private static FrameworkElement BuildMonthNavigationBar(
            PaperPulseStore store,
            CalendarViewSnapshot snap,
            CalendarDayKey todayKey,
            bool isViewingTodayMonth,
            Action onRequestRebuild)
        {
            var bar = new DockPanel { LastChildFill = false };

            var prevBtn = CreateMonthNavBtn("‹", "上一个月", false, () =>
            {
                store.StepCalendarMonth(-1);
                onRequestRebuild();
            });
            DockPanel.SetDock(prevBtn, Dock.Left);
            bar.Children.Add(prevBtn);

            var rightNav = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (!isViewingTodayMonth || snap.SelectedDay != todayKey)
            {
                var todayBtn = CreateMonthNavBtn("今", "回到今天", true, () =>
                {
                    store.JumpCalendarToToday();
                    onRequestRebuild();
                });
                todayBtn.Margin = new Thickness(0, 0, 4, 0);
                rightNav.Children.Add(todayBtn);
            }

            var nextBtn = CreateMonthNavBtn("›", "下一个月", false, () =>
            {
                store.StepCalendarMonth(1);
                onRequestRebuild();
            });
            rightNav.Children.Add(nextBtn);
            DockPanel.SetDock(rightNav, Dock.Right);
            bar.Children.Add(rightNav);

            var centerRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(7, 0, 4, 0)
            };
            centerRow.Children.Add(new TextBlock
            {
                Text = snap.MonthTitle,
                FontFamily = GlassTheme.UiFont,
                FontSize = 13.2,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 6, 0)
            });

            if (snap.WatchedMonthCount > 0)
            {
                centerRow.Children.Add(CreateCountChip($"关注 {snap.WatchedMonthCount}", GlassTheme.RankAGoldColor, GlassTheme.RankAGoldBrush));
            }
            if (snap.PersonalMonthCount > 0)
            {
                var pChip = CreateCountChip($"投稿 {snap.PersonalMonthCount}", GlassTheme.RankCCyanColor, GlassTheme.RankCCyanBrush);
                pChip.Margin = new Thickness(4, 0, 0, 0);
                centerRow.Children.Add(pChip);
            }

            bar.Children.Add(centerRow);
            return bar;
        }

        private static Border CreateMonthNavBtn(string glyph, string tooltip, bool emeraldTint, Action onClick)
        {
            var b = new Border
            {
                Width = 24,
                Height = 24,
                CornerRadius = new CornerRadius(7),
                Background = emeraldTint ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14) : GlassTheme.WhiteAlpha(0.07),
                BorderBrush = emeraldTint ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.42) : GlassTheme.WhiteAlpha(0.13),
                BorderThickness = new Thickness(0.8),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = tooltip,
                Child = new TextBlock
                {
                    Text = glyph,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = emeraldTint ? 10.0 : 12.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = emeraldTint ? GlassTheme.EmeraldBrush : GlassTheme.TextPrimaryBrush,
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

        private static Border CreateCountChip(string text, Color tint, Brush fg)
        {
            return new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = GlassTheme.AlphaBrush(tint, 0.15),
                Padding = new Thickness(5.5, 1.5, 5.5, 1.8),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = text,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.0,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = fg
                }
            };
        }

        private static FrameworkElement BuildPreviewFallbackBanner()
        {
            return new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, 0.10),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, 0.28),
                BorderThickness = new Thickness(0.75),
                Padding = new Thickness(8, 4, 8, 4),
                Child = new TextBlock
                {
                    Text = "✦ 尚未点亮 ★ 关注会议，当前预览近期临期学术节点",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.6,
                    Foreground = GlassTheme.TextSecondaryBrush,
                    TextTrimming = TextTrimming.CharacterEllipsis
                }
            };
        }

        private static FrameworkElement BuildWeekdayHeaderRow()
        {
            var grid = new UniformGrid { Columns = 7 };
            for (var i = 0; i < AcademicCalendarEngine.WeekdayHeaders.Length; i++)
            {
                grid.Children.Add(new TextBlock
                {
                    Text = AcademicCalendarEngine.WeekdayHeaders[i],
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.8,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = i >= 5 ? GlassTheme.TextMutedBrush : GlassTheme.TextSecondaryBrush,
                    HorizontalAlignment = HorizontalAlignment.Center
                });
            }
            return grid;
        }

        private static FrameworkElement BuildMonthGrid(
            PaperPulseStore store,
            CalendarViewSnapshot snap,
            Action onClearChartHover,
            Action onRequestRebuild)
        {
            var grid = new UniformGrid { Rows = 6, Columns = 7 };

            foreach (var cell in snap.Cells)
            {
                var captured = cell;
                var isSelected = cell.DayKey == snap.SelectedDay;
                var hasEntries = cell.Entries.Count > 0;

                Brush baseFill;
                if (isSelected)
                {
                    baseFill = cell.HasAcceptedCelebration
                        ? GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, 0.24)
                        : GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.20);
                }
                else if (cell.HasAcceptedCelebration)
                {
                    baseFill = GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, cell.IsCurrentMonth ? 0.14 : 0.07);
                }
                else if (cell.IsToday)
                {
                    baseFill = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.08);
                }
                else if (hasEntries && cell.IsCurrentMonth)
                {
                    baseFill = GlassTheme.WhiteAlpha(0.05);
                }
                else
                {
                    baseFill = GlassTheme.WhiteAlpha(cell.IsCurrentMonth ? 0.018 : 0.006);
                }

                Brush baseBorder;
                if (isSelected)
                {
                    baseBorder = cell.HasAcceptedCelebration
                        ? GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, 0.82)
                        : GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.78);
                }
                else if (cell.HasAcceptedCelebration)
                {
                    baseBorder = GlassTheme.AlphaBrush(GlassTheme.RankAGoldColor, 0.50);
                }
                else if (cell.IsToday)
                {
                    baseBorder = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.52);
                }
                else if (cell.HasUrgentDeadline && cell.IsCurrentMonth)
                {
                    baseBorder = GlassTheme.AlphaBrush(GlassTheme.UrgentCoralColor, 0.40);
                }
                else
                {
                    baseBorder = GlassTheme.WhiteAlpha(hasEntries && cell.IsCurrentMonth ? 0.11 : 0.04);
                }

                Brush textBrush;
                if (!cell.IsCurrentMonth)
                {
                    textBrush = GlassTheme.WhiteAlpha(0.24);
                }
                else if (isSelected)
                {
                    textBrush = Brushes.White;
                }
                else if (cell.HasAcceptedCelebration)
                {
                    textBrush = GlassTheme.RankAGoldBrush;
                }
                else if (cell.IsToday)
                {
                    textBrush = GlassTheme.EmeraldBrush;
                }
                else if (hasEntries)
                {
                    textBrush = GlassTheme.TextPrimaryBrush;
                }
                else
                {
                    textBrush = cell.IsWeekend ? GlassTheme.TextMutedBrush : GlassTheme.TextSecondaryBrush;
                }

                var cellStack = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                };

                cellStack.Children.Add(new TextBlock
                {
                    Text = cell.DayKey.Day.ToString(),
                    FontFamily = GlassTheme.MonoFont,
                    FontSize = 10.8,
                    FontWeight = (isSelected || cell.IsToday || hasEntries) ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = textBrush,
                    HorizontalAlignment = HorizontalAlignment.Center
                });

                // Dual-Shape Event Markers: Circles = Watched Venues, Capsules/Halo = Personal Submissions
                var markersRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Height = 7,
                    Margin = new Thickness(0, 2, 0, 0)
                };
                foreach (var entry in cell.Entries.Take(3))
                {
                    var glyph = BuildMarkerGlyph(entry);
                    glyph.Margin = new Thickness(1, 0, 1, 0);
                    markersRow.Children.Add(glyph);
                }
                if (cell.Entries.Count > 3)
                {
                    markersRow.Children.Add(new TextBlock
                    {
                        Text = "+",
                        FontFamily = GlassTheme.MonoFont,
                        FontSize = 7.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = GlassTheme.TextSecondaryBrush,
                        VerticalAlignment = VerticalAlignment.Center
                    });
                }
                cellStack.Children.Add(markersRow);

                var tile = new Border
                {
                    Height = 33,
                    Margin = new Thickness(1.4),
                    CornerRadius = new CornerRadius(8),
                    Background = baseFill,
                    BorderBrush = baseBorder,
                    BorderThickness = new Thickness(isSelected || cell.IsToday ? 1.0 : 0.75),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Child = cellStack
                };

                tile.MouseEnter += (_, _) =>
                {
                    if (!isSelected)
                    {
                        tile.Background = GlassTheme.WhiteAlpha(0.11);
                        tile.BorderBrush = GlassTheme.WhiteAlpha(0.26);
                    }
                };
                tile.MouseLeave += (_, _) =>
                {
                    if (!isSelected)
                    {
                        tile.Background = baseFill;
                        tile.BorderBrush = baseBorder;
                    }
                };
                tile.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    onClearChartHover();
                    store.SelectCalendarDay(captured.DayKey, autoPinFirstEntry: true);
                    onRequestRebuild();
                };

                grid.Children.Add(tile);
            }

            return grid;
        }

        private static FrameworkElement BuildMarkerGlyph(CalendarEventEntry entry)
        {
            var brush = EntryAccentBrush(entry);
            switch (entry.Kind)
            {
                case CalendarEntryKind.PersonalAcceptedMilestone:
                {
                    var g = new Grid { Width = 7, Height = 7, VerticalAlignment = VerticalAlignment.Center };
                    g.Children.Add(new Shapes.Ellipse
                    {
                        Width = 7,
                        Height = 7,
                        Fill = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.38)
                    });
                    g.Children.Add(new Shapes.Ellipse
                    {
                        Width = 4.6,
                        Height = 4.6,
                        Fill = GlassTheme.RankAGoldBrush,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    return g;
                }
                case CalendarEntryKind.PersonalHistoryMilestone:
                case CalendarEntryKind.PersonalUpcomingDeadline:
                    return new Border
                    {
                        Width = 7.6,
                        Height = 4.4,
                        CornerRadius = new CornerRadius(2.2),
                        Background = brush,
                        VerticalAlignment = VerticalAlignment.Center
                    };
                default:
                    return new Shapes.Ellipse
                    {
                        Width = 4.8,
                        Height = 4.8,
                        Fill = brush,
                        VerticalAlignment = VerticalAlignment.Center
                    };
            }
        }

        private static FrameworkElement BuildLegendAndQuickLogBar(
            CalendarViewSnapshot snap,
            Action onOpenPrefilledWorkForm)
        {
            var bar = new DockPanel { LastChildFill = false };

            var quickAddBtn = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.13),
                BorderBrush = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.38),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(7.5, 3, 7.5, 3.2),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                ToolTip = $"以 {snap.SelectedDay.ShortDateLabel} 作为默认日期，快速新建科研工作或记录投稿节点",
                Child = new TextBlock
                {
                    Text = $"⊕ 在 {snap.SelectedDay.ShortDateLabel} 记投稿",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.EmeraldBrush
                }
            };
            quickAddBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onOpenPrefilledWorkForm();
            };
            DockPanel.SetDock(quickAddBtn, Dock.Right);
            bar.Children.Add(quickAddBtn);

            var legendRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            legendRow.Children.Add(BuildLegendItem(
                new Shapes.Ellipse { Width = 5, Height = 5, Fill = GlassTheme.RankAGoldBrush },
                "关注会议"));
            legendRow.Children.Add(BuildLegendItem(
                new Border { Width = 7.5, Height = 4.3, CornerRadius = new CornerRadius(2.1), Background = GlassTheme.RankCCyanBrush },
                "我的投稿"));
            legendRow.Children.Add(BuildLegendItem(
                new Shapes.Ellipse
                {
                    Width = 5.4,
                    Height = 5.4,
                    Fill = GlassTheme.RankAGoldBrush,
                    Stroke = GlassTheme.EmeraldBrush,
                    StrokeThickness = 1.0
                },
                "录用"));
            bar.Children.Add(legendRow);

            return bar;
        }

        private static FrameworkElement BuildLegendItem(FrameworkElement glyph, string text)
        {
            var sp = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 8, 0)
            };
            glyph.VerticalAlignment = VerticalAlignment.Center;
            glyph.Margin = new Thickness(0, 0, 3, 0);
            sp.Children.Add(glyph);
            sp.Children.Add(new TextBlock
            {
                Text = text,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.2,
                Foreground = GlassTheme.TextMutedBrush,
                VerticalAlignment = VerticalAlignment.Center
            });
            return sp;
        }

        private static FrameworkElement BuildAgendaScrollSection(
            PaperPulseStore store,
            CalendarViewSnapshot snap,
            Action onClearChartHover,
            Action onRequestRebuild)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };

            // Group 1: Selected Day Header
            var dayHdr = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 4) };
            dayHdr.Children.Add(new TextBlock
            {
                Text = $"{snap.SelectedDay.ShortDateLabel} · 当日脉搏",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.4,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                VerticalAlignment = VerticalAlignment.Center
            });
            if (snap.SelectedDayEntries.Count > 0)
            {
                var cntChip = CreateCountChip(snap.SelectedDayEntries.Count.ToString(), GlassTheme.EmeraldColor, GlassTheme.EmeraldBrush);
                cntChip.Margin = new Thickness(5, 0, 0, 0);
                dayHdr.Children.Add(cntChip);
            }
            stack.Children.Add(dayHdr);

            if (snap.SelectedDayEntries.Count == 0)
            {
                stack.Children.Add(new TextBlock
                {
                    Text = "当日暂无已关注会议或个人投稿节点",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.8,
                    Foreground = GlassTheme.TextMutedBrush,
                    Margin = new Thickness(2, 1, 0, 4)
                });
            }
            else
            {
                foreach (var entry in snap.SelectedDayEntries)
                {
                    stack.Children.Add(BuildAgendaRow(entry, store, showDatePrefix: false, onClearChartHover, onRequestRebuild));
                }
            }

            // Group 2: Other entries in the same month
            var otherMonthEntries = snap.MonthEntries.Where(e => e.DayKey != snap.SelectedDay).ToList();
            if (otherMonthEntries.Count > 0)
            {
                stack.Children.Add(new TextBlock
                {
                    Text = $"本月其他节点 ({otherMonthEntries.Count})",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.9,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = GlassTheme.TextSecondaryBrush,
                    Margin = new Thickness(0, 6, 0, 3)
                });

                foreach (var entry in otherMonthEntries)
                {
                    stack.Children.Add(BuildAgendaRow(entry, store, showDatePrefix: true, onClearChartHover, onRequestRebuild));
                }
            }
            else if (snap.MonthEntries.Count == 0)
            {
                stack.Children.Add(BuildEmptyMonthCard(store, snap.AllEntries.Count > 0, onRequestRebuild));
            }

            return new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = stack
            };
        }

        private static FrameworkElement BuildAgendaRow(
            CalendarEventEntry entry,
            PaperPulseStore store,
            bool showDatePrefix,
            Action onClearChartHover,
            Action onRequestRebuild)
        {
            var isPinned = !string.IsNullOrEmpty(entry.LinkedDisplayItemId) && store.PinnedItem?.Id == entry.LinkedDisplayItemId;
            var accentColor = EntryAccentColor(entry);
            var accentBrush = EntryAccentBrush(entry);
            var maskPersonal = store.IsPrivacyMaskActive && entry.Kind.IsPersonal();

            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            FrameworkElement leadVisual;
            if (showDatePrefix)
            {
                leadVisual = new TextBlock
                {
                    Text = $"{entry.DayKey.Month:D2}/{entry.DayKey.Day:D2}",
                    FontFamily = GlassTheme.MonoFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.TextMutedBrush,
                    Width = 36,
                    TextWrapping = TextWrapping.NoWrap,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 5, 0)
                };
            }
            else
            {
                var g = BuildMarkerGlyph(entry);
                g.Margin = new Thickness(1, 0, 6, 0);
                leadVisual = g;
            }
            Grid.SetColumn(leadVisual, 0);
            grid.Children.Add(leadVisual);

            var rankBadge = GlassTheme.CreateRankBadge(entry.Rank);
            rankBadge.VerticalAlignment = VerticalAlignment.Center;
            rankBadge.Margin = new Thickness(0, 0, 6, 0);
            Grid.SetColumn(rankBadge, 1);
            grid.Children.Add(rankBadge);

            var midCol = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
            var topLine = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            topLine.Children.Add(new TextBlock
            {
                Text = entry.VenueAbbr,
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.8,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush,
                Margin = new Thickness(0, 0, 4.5, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            topLine.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = GlassTheme.AlphaBrush(accentColor, 0.16),
                Padding = new Thickness(4.5, 0.8, 4.5, 1.0),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = entry.BadgeLabel,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 8.9,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = accentBrush
                }
            });
            midCol.Children.Add(topLine);

            midCol.Children.Add(new TextBlock
            {
                Text = maskPersonal ? "🔒 个人投稿记录（组会隐私保护中）" : entry.Title,
                FontFamily = GlassTheme.UiFont,
                FontSize = 9.5,
                Foreground = GlassTheme.TextSecondaryBrush,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 1, 4, 0)
            });
            Grid.SetColumn(midCol, 2);
            grid.Children.Add(midCol);

            var relTxt = new TextBlock
            {
                Text = RelativeDayTag(entry, store.Now),
                FontFamily = GlassTheme.MonoFont,
                FontSize = 9.4,
                FontWeight = FontWeights.SemiBold,
                Foreground = (entry.IsUrgent && !entry.IsPast)
                    ? GlassTheme.UrgentCoralBrush
                    : (entry.IsPast ? GlassTheme.TextMutedBrush : GlassTheme.TextSecondaryBrush),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(relTxt, 3);
            grid.Children.Add(relTxt);

            var baseBg = isPinned ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14) : GlassTheme.WhiteAlpha(0.04);
            var baseBorder = isPinned ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.48) : GlassTheme.WhiteAlpha(0.07);

            var rowBorder = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = baseBg,
                BorderBrush = baseBorder,
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(7, 5, 7, 5),
                Child = grid
            };

            // Contiguous 0px-gap outer hit wrapper so sliding across agenda rows has zero hover dead-zone
            var hitSlot = new Border
            {
                Background = Brushes.Transparent,
                Padding = new Thickness(0, 2.0, 0, 2.0),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = rowBorder
            };

            hitSlot.MouseEnter += (_, _) =>
            {
                if (!isPinned)
                {
                    rowBorder.Background = GlassTheme.WhiteAlpha(0.10);
                    rowBorder.BorderBrush = GlassTheme.WhiteAlpha(0.22);
                }
                if (store.PinnedItem == null &&
                    store.ResolveDisplayItemById(entry.LinkedDisplayItemId) is { } resolved &&
                    store.HoveredItem?.Id != resolved.Id)
                {
                    onClearChartHover();
                    store.HoveredItem = resolved;
                }
            };
            hitSlot.MouseLeave += (_, _) =>
            {
                if (!isPinned)
                {
                    rowBorder.Background = baseBg;
                    rowBorder.BorderBrush = baseBorder;
                }
            };
            hitSlot.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClearChartHover();
                store.SelectCalendarEntry(entry);
                onRequestRebuild();
            };

            return hitSlot;
        }

        private static FrameworkElement BuildEmptyMonthCard(
            PaperPulseStore store,
            bool hasAnyEntriesInScope,
            Action onRequestRebuild)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };
            stack.Children.Add(new TextBlock
            {
                Text = store.CalendarScope == CalendarScopeFilter.PersonalSubmissions
                    ? "本月暂无个人投稿里程碑或待办截止日"
                    : "本月暂无已关注会议或个人投稿节点",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.0,
                Foreground = GlassTheme.TextMutedBrush
            });

            if (hasAnyEntriesInScope)
            {
                var jumpBtn = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14),
                    Padding = new Thickness(8, 4, 8, 4),
                    Margin = new Thickness(0, 6, 0, 0),
                    HorizontalAlignment = HorizontalAlignment.Left,
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Child = new TextBlock
                    {
                        Text = "⌖ 跳至最近的学术节点月份",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 9.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.EmeraldBrush
                    }
                };
                jumpBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.JumpCalendarToNearestEntry();
                    onRequestRebuild();
                };
                stack.Children.Add(jumpBtn);
            }

            return new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.WhiteAlpha(0.03),
                Padding = new Thickness(8),
                Margin = new Thickness(0, 4, 0, 0),
                Child = stack
            };
        }

        private static Color EntryAccentColor(CalendarEventEntry entry)
        {
            if (entry.IsUrgent && !entry.IsPast) return GlassTheme.UrgentCoralColor;
            return entry.Kind switch
            {
                CalendarEntryKind.PersonalAcceptedMilestone => GlassTheme.EmeraldColor,
                CalendarEntryKind.PersonalUpcomingDeadline => GlassTheme.LockAmberColor,
                CalendarEntryKind.PersonalHistoryMilestone => GlassTheme.RankCCyanColor,
                CalendarEntryKind.WatchedDecision or CalendarEntryKind.WatchedRebuttal => GlassTheme.EmeraldColor,
                _ => GlassTheme.RankAGoldColor
            };
        }

        private static Brush EntryAccentBrush(CalendarEventEntry entry)
        {
            if (entry.IsUrgent && !entry.IsPast) return GlassTheme.UrgentCoralBrush;
            return entry.Kind switch
            {
                CalendarEntryKind.PersonalAcceptedMilestone => GlassTheme.EmeraldBrush,
                CalendarEntryKind.PersonalUpcomingDeadline => GlassTheme.LockAmberBrush,
                CalendarEntryKind.PersonalHistoryMilestone => GlassTheme.RankCCyanBrush,
                CalendarEntryKind.WatchedDecision or CalendarEntryKind.WatchedRebuttal => GlassTheme.EmeraldBrush,
                _ => GlassTheme.RankAGoldBrush
            };
        }

        private static string RelativeDayTag(CalendarEventEntry entry, DateTimeOffset now)
        {
            var diffSec = (entry.Timestamp - now).TotalSeconds;
            if (Math.Abs(diffSec) < 3600 && entry.DayKey == CalendarDayKey.FromDate(now))
            {
                return "今天";
            }
            if (diffSec > 0)
            {
                return DeadlineTimeEngine.FormatCompactCountdown(entry.Timestamp, now);
            }
            var daysAgo = (int)(Math.Abs(diffSec) / 86400.0);
            return daysAgo == 0 ? "今日已过" : $"{daysAgo}天前";
        }
    }
}
