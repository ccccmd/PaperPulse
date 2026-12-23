using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;

namespace PaperPulse.Windows.Views
{
    public sealed class WorkFormDraftState
    {
        public int WorkMode { get; set; } // 0: New work, 1: Append to existing work
        public string SelectedWorkId { get; set; } = string.Empty;
        public string PaperTitle { get; set; } = string.Empty;
        public SubmissionEventKind EventKind { get; set; } = SubmissionEventKind.Drafting;
        public string VenueAbbr { get; set; } = string.Empty;
        public CCFDomain Domain { get; set; } = CCFDomain.DS;
        public CCFRank Rank { get; set; } = CCFRank.A;
        public DateTime EventDate { get; set; } = DateTime.Today;
        public string ManuscriptId { get; set; } = string.Empty;
        public string ReviewScores { get; set; } = string.Empty;
        public bool HasNextDeadline { get; set; } = true;
        public DateTime DeadlineDate { get; set; } = DateTime.Today.AddDays(30);
        public string Notes { get; set; } = string.Empty;

        public void ResetFromStore(PaperPulseStore store)
        {
            VenueAbbr = store.PrefilledRevisionVenue;
            Domain = store.PrefilledRevisionDomain;
            Rank = store.PrefilledRevisionRank;
            EventDate = store.PrefilledEventDate?.LocalDateTime.Date ?? DateTime.Today;
            ManuscriptId = string.Empty;
            ReviewScores = string.Empty;
            Notes = string.Empty;

            var editMetaId = store.EditingExistingWorkMetadataId;
            var editMetaWork = !string.IsNullOrEmpty(editMetaId)
                ? store.ResearchWorks.FirstOrDefault(w => w.Id == editMetaId)
                : null;

            var editId = store.EditingWorkIdForNewEvent;
            var editWork = !string.IsNullOrEmpty(editId)
                ? store.ResearchWorks.FirstOrDefault(w => w.Id == editId)
                : null;

            if (editMetaWork != null)
            {
                WorkMode = 2;
                SelectedWorkId = editMetaWork.Id;
                PaperTitle = editMetaWork.Title;
                VenueAbbr = editMetaWork.CurrentVenueAbbr;
                Domain = editMetaWork.Domain;
                Rank = editMetaWork.CurrentRank;
                HasNextDeadline = editMetaWork.NextDeadline != null;
                DeadlineDate = editMetaWork.NextDeadline?.LocalDateTime.Date ?? DateTime.Today.AddDays(30);
            }
            else if (editWork != null)
            {
                WorkMode = 1;
                SelectedWorkId = editWork.Id;
                PaperTitle = editWork.Title;
                EventKind = SubmissionEventKindExtensions.SuggestedNextAfter(editWork.LatestEvent?.Kind);
                HasNextDeadline = EventKind.ExpectsFollowUpDeadline();
                DeadlineDate = store.PrefilledTargetDeadline is { } pre && pre > DateTimeOffset.Now
                    ? pre.LocalDateTime.Date
                    : DateTime.Today.AddDays(EventKind.DefaultFollowUpDays());
            }
            else
            {
                WorkMode = 0;
                SelectedWorkId = store.ResearchWorks.FirstOrDefault(w => !w.IsArchived)?.Id ?? string.Empty;
                PaperTitle = string.Empty;
                EventKind = SubmissionEventKind.Drafting;
                HasNextDeadline = true;
                if (store.PrefilledTargetDeadline is { } pre && pre > DateTimeOffset.Now)
                {
                    DeadlineDate = pre.LocalDateTime.Date;
                }
                else if (store.SuggestedDeadline(VenueAbbr) is { } sug && sug > DateTimeOffset.Now)
                {
                    DeadlineDate = sug.LocalDateTime.Date;
                }
                else
                {
                    DeadlineDate = DateTime.Today.AddDays(30);
                }
            }
        }
    }

    public static class OverlaysBuilder
    {
        public static FrameworkElement BuildAddWorkOverlay(
            PaperPulseStore store,
            WorkFormDraftState draft,
            Action onRequestRebuild)
        {
            var activeWorks = store.ResearchWorks.Where(w => !w.IsArchived).ToList();
            var editableWorks = store.ShowArchivedWorks ? store.ResearchWorks.ToList() : activeWorks;
            var isAppending = draft.WorkMode == 1 && activeWorks.Count > 0;
            var isEditingMeta = draft.WorkMode == 2 && store.ResearchWorks.Count > 0;

            var outer = new DockPanel { Margin = new Thickness(15) };

            // Top Header
            var topBar = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 10) };
            var closeBtn = new TextBlock
            {
                Text = "✕",
                FontSize = 13,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextMutedBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                VerticalAlignment = VerticalAlignment.Center
            };
            closeBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                store.IsShowingAddRevision = false;
                store.EditingWorkIdForNewEvent = null;
                store.EditingExistingWorkMetadataId = null;
                onRequestRebuild();
            };
            DockPanel.SetDock(closeBtn, Dock.Right);
            topBar.Children.Add(closeBtn);

            topBar.Children.Add(new TextBlock
            {
                Text = isEditingMeta
                    ? "✎ 修改科研工作信息"
                    : (isAppending ? "⑂ 记录工作新进展 / 转投" : "⊕ 新建科研工作投稿档案"),
                FontFamily = GlassTheme.UiFont,
                FontSize = 13.8,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush
            });
            DockPanel.SetDock(topBar, Dock.Top);
            outer.Children.Add(topBar);

            // Bottom Submit / Cancel Footer
            var footerGrid = new Grid { Margin = new Thickness(0, 10, 0, 0) };
            footerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            footerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(8) });
            footerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.2, GridUnitType.Star) });

            var cancelBorder = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = GlassTheme.WhiteAlpha(0.08),
                Padding = new Thickness(0, 7.5, 0, 7.5),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = "取消",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 12,
                    FontWeight = FontWeights.Medium,
                    Foreground = GlassTheme.TextSecondaryBrush,
                    HorizontalAlignment = HorizontalAlignment.Center
                }
            };
            cancelBorder.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                store.IsShowingAddRevision = false;
                store.EditingWorkIdForNewEvent = null;
                store.EditingExistingWorkMetadataId = null;
                onRequestRebuild();
            };
            Grid.SetColumn(cancelBorder, 0);
            footerGrid.Children.Add(cancelBorder);

            var submitBorder = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = GlassTheme.EmeraldBrush,
                Padding = new Thickness(0, 7.5, 0, 7.5),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = isEditingMeta ? "保存修改" : (isAppending ? "记入投稿历程" : "建立工作档案"),
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 12,
                    FontWeight = FontWeights.Bold,
                    Foreground = GlassTheme.DarkBadgeFgBrush,
                    HorizontalAlignment = HorizontalAlignment.Center
                }
            };
            submitBorder.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                var cleanVenue = (draft.VenueAbbr ?? "").Trim();
                var fallbackVenue = string.IsNullOrWhiteSpace(store.PrefilledRevisionVenue)
                    ? draft.Domain.RepresentativeVenueAbbr()
                    : store.PrefilledRevisionVenue;
                var finalVenue = string.IsNullOrEmpty(cleanVenue) ? fallbackVenue : cleanVenue;

                DateTimeOffset? nextDdl = null;
                if (draft.HasNextDeadline)
                {
                    var d = draft.DeadlineDate.Date;
                    var localOffset = TimeZoneInfo.Local.GetUtcOffset(d);
                    nextDdl = new DateTimeOffset(d.Year, d.Month, d.Day, 23, 59, 59, localOffset);
                }
                var evOffset = new DateTimeOffset(draft.EventDate.Date, TimeZoneInfo.Local.GetUtcOffset(draft.EventDate.Date));

                if (isEditingMeta)
                {
                    var targetId = string.IsNullOrEmpty(draft.SelectedWorkId)
                        ? (store.EditingExistingWorkMetadataId ?? store.ResearchWorks[0].Id)
                        : draft.SelectedWorkId;
                    store.UpdateResearchWorkMetadata(
                        targetId,
                        draft.PaperTitle,
                        finalVenue,
                        draft.Domain,
                        draft.Rank,
                        nextDdl);
                }
                else if (isAppending)
                {
                    var targetId = string.IsNullOrEmpty(draft.SelectedWorkId)
                        ? activeWorks[0].Id
                        : draft.SelectedWorkId;
                    store.AppendJourneyEvent(
                        targetId,
                        draft.EventKind,
                        evOffset,
                        finalVenue,
                        draft.Domain,
                        draft.Rank,
                        draft.ManuscriptId,
                        draft.ReviewScores,
                        draft.Notes,
                        nextDdl);
                }
                else
                {
                    var cleanTitle = (draft.PaperTitle ?? "").Trim();
                    var finalTitle = string.IsNullOrEmpty(cleanTitle) ? $"{finalVenue} 在研论文工作" : cleanTitle;
                    store.CreateResearchWork(
                        finalTitle,
                        finalVenue,
                        draft.Domain,
                        draft.Rank,
                        draft.EventKind,
                        evOffset,
                        draft.ManuscriptId,
                        draft.ReviewScores,
                        draft.Notes,
                        nextDdl);
                }

                store.IsShowingAddRevision = false;
                store.EditingWorkIdForNewEvent = null;
                store.EditingExistingWorkMetadataId = null;
                onRequestRebuild();
            };
            Grid.SetColumn(submitBorder, 2);
            footerGrid.Children.Add(submitBorder);
            DockPanel.SetDock(footerGrid, Dock.Bottom);
            outer.Children.Add(footerGrid);

            // Scrollable Form Body
            var form = new StackPanel { Orientation = Orientation.Vertical };

            if (activeWorks.Count > 0 || isEditingMeta)
            {
                var modeGrid = new Grid { Margin = new Thickness(0, 0, 0, 9) };
                modeGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                modeGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(5) });
                modeGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.15, GridUnitType.Star) });
                modeGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(5) });
                modeGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.95, GridUnitType.Star) });

                var m0 = CreateModeTab("新建工作", draft.WorkMode == 0, () => { draft.WorkMode = 0; onRequestRebuild(); });
                var m1 = CreateModeTab("记新进展/转投", draft.WorkMode == 1, () =>
                {
                    if (activeWorks.Count == 0) return;
                    draft.WorkMode = 1;
                    var w = activeWorks.FirstOrDefault(x => x.Id == draft.SelectedWorkId) ?? activeWorks[0];
                    draft.SelectedWorkId = w.Id;
                    draft.PaperTitle = w.Title;
                    draft.VenueAbbr = w.CurrentVenueAbbr;
                    draft.Domain = w.Domain;
                    draft.Rank = w.CurrentRank;
                    onRequestRebuild();
                });
                var m2 = CreateModeTab("修改信息", draft.WorkMode == 2, () =>
                {
                    var pool = store.ResearchWorks;
                    if (pool.Count == 0) return;
                    draft.WorkMode = 2;
                    var w = pool.FirstOrDefault(x => x.Id == draft.SelectedWorkId) ?? pool[0];
                    draft.SelectedWorkId = w.Id;
                    draft.PaperTitle = w.Title;
                    draft.VenueAbbr = w.CurrentVenueAbbr;
                    draft.Domain = w.Domain;
                    draft.Rank = w.CurrentRank;
                    draft.HasNextDeadline = w.NextDeadline != null;
                    if (w.NextDeadline.HasValue) draft.DeadlineDate = w.NextDeadline.Value.LocalDateTime.Date;
                    onRequestRebuild();
                });
                Grid.SetColumn(m0, 0);
                Grid.SetColumn(m1, 2);
                Grid.SetColumn(m2, 4);
                modeGrid.Children.Add(m0);
                modeGrid.Children.Add(m1);
                modeGrid.Children.Add(m2);
                form.Children.Add(modeGrid);
            }

            if (isAppending || (isEditingMeta && editableWorks.Count > 1))
            {
                var pickerPool = isEditingMeta ? editableWorks : activeWorks;
                form.Children.Add(SectionLabel(isEditingMeta ? "选择要修改的工作档案" : "选择要推进的科研工作"));
                foreach (var work in pickerPool)
                {
                    var sel = draft.SelectedWorkId == work.Id;
                    var row = new DockPanel { LastChildFill = false };
                    var trailTxt = new TextBlock
                    {
                        Text = work.VenueTrailSummary,
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 9.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = GlassTheme.EmeraldBrush,
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    DockPanel.SetDock(trailTxt, Dock.Right);
                    row.Children.Add(trailTxt);
                    var displayTitle = store.IsPrivacyMaskActive
                        ? $"🔒 {store.MaskedWorkTitle(work.Title)}"
                        : work.Title;
                    row.Children.Add(new TextBlock
                    {
                        Text = $"{(sel ? "◉" : "○")} {displayTitle}",
                        FontFamily = GlassTheme.UiFont,
                        FontSize = 11.2,
                        FontWeight = sel ? FontWeights.SemiBold : FontWeights.Normal,
                        Foreground = GlassTheme.TextPrimaryBrush,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });

                    var box = new Border
                    {
                        CornerRadius = new CornerRadius(8),
                        Background = sel ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.14) : GlassTheme.WhiteAlpha(0.05),
                        Padding = new Thickness(8, 5.5, 8, 5.5),
                        Margin = new Thickness(0, 0, 0, 4),
                        Cursor = Cursors.Hand,
                        Tag = "Interactive",
                        Child = row
                    };
                    var captured = work;
                    box.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        draft.SelectedWorkId = captured.Id;
                        draft.PaperTitle = captured.Title;
                        draft.VenueAbbr = captured.CurrentVenueAbbr;
                        draft.Domain = captured.Domain;
                        draft.Rank = captured.CurrentRank;
                        if (isEditingMeta)
                        {
                            draft.HasNextDeadline = captured.NextDeadline != null;
                            if (captured.NextDeadline.HasValue) draft.DeadlineDate = captured.NextDeadline.Value.LocalDateTime.Date;
                        }
                        onRequestRebuild();
                    };
                    form.Children.Add(box);
                }
            }

            if (!isAppending)
            {
                form.Children.Add(SectionLabel("科研工作简称 / 论文标题"));
                var titleBox = CreateGlassTextBox(draft.PaperTitle, "例如 GraphRAG: 面向知识密集推理的检索增强", val => draft.PaperTitle = val);
                titleBox.Margin = new Thickness(0, 0, 0, 8);
                form.Children.Add(titleBox);
            }

            // Event Kind Picker (only when creating or appending an event)
            if (!isEditingMeta)
            {
                form.Children.Add(SectionLabel("本次投稿里程碑节点"));
                var kindWrap = new WrapPanel { Margin = new Thickness(0, 0, 0, 8) };
                foreach (var kind in SubmissionEventKindExtensions.AllKinds)
                {
                    var sel = draft.EventKind == kind;
                    var chip = CreateSelectChip(kind.Label(), sel, GlassTheme.EmeraldColor, () =>
                    {
                        draft.EventKind = kind;
                        draft.HasNextDeadline = kind.ExpectsFollowUpDeadline();
                        if (kind.ExpectsFollowUpDeadline())
                        {
                            if ((kind == SubmissionEventKind.Drafting || kind == SubmissionEventKind.AbstractRegistered) &&
                                store.SuggestedDeadline(draft.VenueAbbr) is { } sug && sug > DateTimeOffset.Now)
                            {
                                draft.DeadlineDate = sug.LocalDateTime.Date;
                            }
                            else
                            {
                                draft.DeadlineDate = DateTime.Today.AddDays(kind.DefaultFollowUpDays());
                            }
                        }
                        onRequestRebuild();
                    });
                    kindWrap.Children.Add(chip);
                }
                form.Children.Add(kindWrap);
            }

            // Target Venue + Dynamic Neutral Presets
            form.Children.Add(SectionLabel("当前目标会议 / 期刊"));
            var venueBox = CreateGlassTextBox(draft.VenueAbbr, "例如 NeurIPS / SIGMOD / ASPLOS / TPAMI", val =>
            {
                draft.VenueAbbr = val;
                var trimmed = val.Trim();
                if (store.AllVenueSuggestions.FirstOrDefault(s => string.Equals(s.Abbr, trimmed, StringComparison.OrdinalIgnoreCase)) is { } match)
                {
                    draft.Domain = match.Domain;
                    draft.Rank = match.Rank;
                }
                if ((draft.EventKind == SubmissionEventKind.Drafting || draft.EventKind == SubmissionEventKind.AbstractRegistered) &&
                    store.SuggestedDeadline(trimmed) is { } sug && sug > DateTimeOffset.Now)
                {
                    draft.DeadlineDate = sug.LocalDateTime.Date;
                }
            });
            venueBox.Margin = new Thickness(0, 0, 0, 5);
            form.Children.Add(venueBox);

            var presetWrap = new WrapPanel { Margin = new Thickness(0, 0, 0, 8) };
            foreach (var preset in store.DynamicNeutralVenuePresets)
            {
                var sel = string.Equals(draft.VenueAbbr, preset, StringComparison.OrdinalIgnoreCase);
                var p = preset;
                presetWrap.Children.Add(CreateSelectChip(p, sel, GlassTheme.EmeraldColor, () =>
                {
                    draft.VenueAbbr = p;
                    if (store.AllVenueSuggestions.FirstOrDefault(s => string.Equals(s.Abbr, p, StringComparison.OrdinalIgnoreCase)) is { } match)
                    {
                        draft.Domain = match.Domain;
                        draft.Rank = match.Rank;
                    }
                    if ((draft.EventKind == SubmissionEventKind.Drafting || draft.EventKind == SubmissionEventKind.AbstractRegistered) &&
                        store.SuggestedDeadline(p) is { } sug && sug > DateTimeOffset.Now)
                    {
                        draft.DeadlineDate = sug.LocalDateTime.Date;
                    }
                    onRequestRebuild();
                }));
            }
            form.Children.Add(presetWrap);

            // Explicit 10-Domain Selector
            form.Children.Add(SectionLabel("所属 CCF 学科方向"));
            var domWrap = new WrapPanel { Margin = new Thickness(0, 0, 0, 8) };
            foreach (var dom in DomainAndRankExtensions.AllDomains)
            {
                var capturedDom = dom;
                domWrap.Children.Add(CreateSelectChip($"{dom} {dom.ShortName()}", draft.Domain == dom, GlassTheme.EmeraldColor, () =>
                {
                    draft.Domain = capturedDom;
                    onRequestRebuild();
                }));
            }
            form.Children.Add(domWrap);

            // CCF Rank & Event Occurrence Date (1:1 parity with macOS rankSelectorSection)
            if (!isEditingMeta)
            {
                form.Children.Add(SectionLabel("CCF 等级与节点发生日期"));
                var rankDateDock = new DockPanel { LastChildFill = true, Margin = new Thickness(0, 0, 0, 8) };
                var evDateBox = CreateValidatedDateTextBox(draft.EventDate, dt => draft.EventDate = dt);
                evDateBox.Width = 104;
                evDateBox.Margin = new Thickness(6, 0, 0, 0);
                DockPanel.SetDock(evDateBox, Dock.Right);
                rankDateDock.Children.Add(evDateBox);

                var rankRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                foreach (var r in DomainAndRankExtensions.StandardTiers)
                {
                    var capturedRank = r;
                    var chip = CreateSelectChip($"CCF {r}", draft.Rank == r, GlassTheme.RankColor(r), () =>
                    {
                        draft.Rank = capturedRank;
                        onRequestRebuild();
                    });
                    chip.Margin = new Thickness(0, 0, 4.5, 0);
                    rankRow.Children.Add(chip);
                }
                rankDateDock.Children.Add(rankRow);
                form.Children.Add(rankDateDock);
            }
            else
            {
                form.Children.Add(SectionLabel("当前目标 CCF 等级"));
                var rankRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 8) };
                foreach (var r in DomainAndRankExtensions.StandardTiers)
                {
                    var capturedRank = r;
                    rankRow.Children.Add(CreateSelectChip($"CCF {r}", draft.Rank == r, GlassTheme.RankColor(r), () =>
                    {
                        draft.Rank = capturedRank;
                        onRequestRebuild();
                    }));
                }
                form.Children.Add(rankRow);
            }

            // Manuscript ID & Review Scores (only when creating or appending an event)
            if (!isEditingMeta)
            {
                var metaGrid = new Grid { Margin = new Thickness(0, 0, 0, 8) };
                metaGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                metaGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(6) });
                metaGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var leftIdCol = new StackPanel();
                leftIdCol.Children.Add(SectionLabel("稿件编号（可选）"));
                leftIdCol.Children.Add(CreateGlassTextBox(draft.ManuscriptId, "#1402 / TPAMI-26-08", v => draft.ManuscriptId = v));
                Grid.SetColumn(leftIdCol, 0);
                metaGrid.Children.Add(leftIdCol);

                var rightScoreCol = new StackPanel();
                rightScoreCol.Children.Add(SectionLabel("审稿评分（可选）"));
                rightScoreCol.Children.Add(CreateGlassTextBox(draft.ReviewScores, "例如 WA / WR / R", v => draft.ReviewScores = v));
                Grid.SetColumn(rightScoreCol, 2);
                metaGrid.Children.Add(rightScoreCol);
                form.Children.Add(metaGrid);
            }

            // Next Deadline Optical Pill Switch + Date Input
            var ddlSwitch = GlassTheme.CreatePillSwitch(
                "设定下一步截稿 / 返修截止倒计时",
                null,
                draft.HasNextDeadline,
                enabled =>
                {
                    draft.HasNextDeadline = enabled;
                    onRequestRebuild();
                });
            ddlSwitch.Margin = new Thickness(0, 0, 0, 6);
            form.Children.Add(ddlSwitch);

            if (draft.HasNextDeadline)
            {
                var dateBox = CreateValidatedDateTextBox(draft.DeadlineDate, dt => draft.DeadlineDate = dt);
                dateBox.Margin = new Thickness(0, 0, 0, 8);
                form.Children.Add(dateBox);
            }

            // Notes (only when creating or appending an event)
            if (!isEditingMeta)
            {
                form.Children.Add(SectionLabel("审稿意见要点 / 阶段复盘备忘（可选）"));
                form.Children.Add(CreateGlassTextBox(draft.Notes, "例如 Reviewer 2 建议补充消融实验与显著性检验", v => draft.Notes = v));
            }

            outer.Children.Add(new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
                Content = form
            });

            return outer;
        }

        public static FrameworkElement BuildSettingsOverlay(
            PaperPulseStore store,
            Action<EdgeDockSide> onSnapEdge,
            Action onTuckEdge,
            Action<WindowPinMode> onApplyPinMode,
            Action<string, string> onSendTestNotification,
            Action onExportWatchlistIcs,
            Action onPreviewSprintIgnition,
            Action onRequestRebuild)
        {
            var outer = new DockPanel { Margin = new Thickness(15, 13, 15, 13) };

            // Header
            var topBar = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 7) };
            var closeBtn = new TextBlock
            {
                Text = "✕",
                FontSize = 13,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextMutedBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                VerticalAlignment = VerticalAlignment.Center
            };
            closeBtn.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                store.IsShowingSettings = false;
                onRequestRebuild();
            };
            DockPanel.SetDock(closeBtn, Dock.Right);
            topBar.Children.Add(closeBtn);
            topBar.Children.Add(new TextBlock
            {
                Text = "⚙ 偏好设置与通知配置",
                FontFamily = GlassTheme.UiFont,
                FontSize = 14,
                FontWeight = FontWeights.Bold,
                Foreground = GlassTheme.TextPrimaryBrush
            });
            DockPanel.SetDock(topBar, Dock.Top);
            outer.Children.Add(topBar);

            // Footer
            var bottomBar = new DockPanel { LastChildFill = false, Margin = new Thickness(0, 6, 0, 0) };
            var quitTxt = new TextBlock
            {
                Text = "退出应用",
                FontFamily = GlassTheme.UiFont,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = GlassTheme.UrgentCoralBrush,
                Cursor = Cursors.Hand,
                Tag = "Interactive"
            };
            quitTxt.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                Application.Current.Shutdown();
            };
            DockPanel.SetDock(quitTxt, Dock.Right);
            bottomBar.Children.Add(quitTxt);
            bottomBar.Children.Add(new TextBlock
            {
                Text = "全局唤出快捷键：Ctrl + Shift + D",
                FontFamily = GlassTheme.UiFont,
                FontSize = 10.5,
                Foreground = GlassTheme.TextMutedBrush
            });
            DockPanel.SetDock(bottomBar, Dock.Bottom);
            outer.Children.Add(bottomBar);

            var body = new StackPanel { Orientation = Orientation.Vertical };

            // 1. Edge Snap & Auto-hide
            body.Children.Add(SectionLabel("屏幕左右贴边吸附与自动隐藏"));
            var snapGrid = new Grid { Margin = new Thickness(0, 0, 0, 7) };
            snapGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            snapGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(5) });
            snapGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            snapGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(5) });
            snapGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.9, GridUnitType.Star) });

            var btnLeft = CreateModeTab("⇤ 贴左边缘", store.Preferences.EdgeDockSide == EdgeDockSide.Left, () =>
            {
                onSnapEdge(EdgeDockSide.Left);
                onRequestRebuild();
            });
            var btnRight = CreateModeTab("贴右边缘 ⇥", store.Preferences.EdgeDockSide == EdgeDockSide.Right, () =>
            {
                onSnapEdge(EdgeDockSide.Right);
                onRequestRebuild();
            });
            var btnTuck = CreateModeTab("缩回侧边", false, () =>
            {
                store.IsShowingSettings = false;
                onTuckEdge();
            });
            Grid.SetColumn(btnLeft, 0);
            Grid.SetColumn(btnRight, 2);
            Grid.SetColumn(btnTuck, 4);
            snapGrid.Children.Add(btnLeft);
            snapGrid.Children.Add(btnRight);
            snapGrid.Children.Add(btnTuck);
            body.Children.Add(snapGrid);

            var autoHideSwitch = GlassTheme.CreatePillSwitch(
                "贴边时鼠标离开自动缩回边缘",
                "缩回为侧边细玻璃条，移近屏幕边缘即滑出",
                store.Preferences.AutoHideWhenDocked,
                enabled =>
                {
                    store.Preferences.AutoHideWhenDocked = enabled;
                    if (enabled && store.Preferences.EdgeDockSide == EdgeDockSide.None) onSnapEdge(EdgeDockSide.Left);
                    store.SavePreferences();
                    onRequestRebuild();
                });
            autoHideSwitch.Margin = new Thickness(0, 0, 0, 6.5);
            body.Children.Add(autoHideSwitch);

            var launchAtLoginSwitch = GlassTheme.CreatePillSwitch(
                "登录系统时自动启动 PaperPulse",
                "开机登录后自动在桌面与系统托盘恢复学术脉搏监控",
                store.Preferences.LaunchAtLogin,
                enabled =>
                {
                    store.SetLaunchAtLogin(enabled);
                    onRequestRebuild();
                });
            launchAtLoginSwitch.Margin = new Thickness(0, 0, 0, 7);
            body.Children.Add(launchAtLoginSwitch);

            // 2. Pin Mode
            body.Children.Add(SectionLabel("桌面窗口停靠模式"));
            foreach (var mode in new[] { WindowPinMode.AlwaysOnTop, WindowPinMode.DesktopPinned, WindowPinMode.HotkeyOverlay })
            {
                var sel = store.Preferences.WindowPinMode == mode;
                var mStack = new StackPanel();
                mStack.Children.Add(new TextBlock
                {
                    Text = $"{(sel ? "◉" : "○")} {mode.Title()}",
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 11.4,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = sel ? GlassTheme.EmeraldBrush : GlassTheme.TextPrimaryBrush
                });
                mStack.Children.Add(new TextBlock
                {
                    Text = mode.Subtitle(),
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 9.6,
                    Foreground = GlassTheme.TextMutedBrush,
                    Margin = new Thickness(14, 0.5, 0, 0)
                });
                var card = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = sel ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.13) : GlassTheme.WhiteAlpha(0.05),
                    Padding = new Thickness(8, 4.2, 8, 4.2),
                    Margin = new Thickness(0, 0, 0, 3.5),
                    Cursor = Cursors.Hand,
                    Tag = "Interactive",
                    Child = mStack
                };
                var captured = mode;
                card.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    store.Preferences.WindowPinMode = captured;
                    store.SavePreferences();
                    onApplyPinMode(captured);
                    onRequestRebuild();
                };
                body.Children.Add(card);
            }

            // 3. Glass Opacity Slider
            var opHeader = new DockPanel { Margin = new Thickness(0, 5, 0, 3) };
            var opValText = new TextBlock
            {
                Text = $"{(int)(store.Preferences.GlassDarkness * 100)}%",
                FontFamily = GlassTheme.MonoFont,
                FontSize = 11,
                Foreground = GlassTheme.EmeraldBrush
            };
            DockPanel.SetDock(opValText, Dock.Right);
            opHeader.Children.Add(opValText);
            opHeader.Children.Add(SectionLabel("毛玻璃烟熏底色浓度"));
            body.Children.Add(opHeader);

            var slider = new Slider
            {
                Minimum = 0.18,
                Maximum = 0.78,
                Value = store.Preferences.GlassDarkness,
                Margin = new Thickness(0, 0, 0, 7)
            };
            slider.ValueChanged += (_, e) =>
            {
                store.Preferences.GlassDarkness = e.NewValue;
                opValText.Text = $"{(int)(e.NewValue * 100)}%";
                store.SavePreferences();
            };
            slider.PreviewMouseLeftButtonUp += (_, _) => onRequestRebuild();
            body.Children.Add(slider);

            // 3b. Dynamic Pulse, Specular Optics & Celebration Motion Toggle + Instant Preview
            var fxSwitch = GlassTheme.CreatePillSwitch(
                "开启灵动脉搏与光学追光动效",
                "实时心电脉冲、光标玻璃折射与录用礼花（隐藏时 0 功耗）",
                store.Preferences.EnableDynamicEffects,
                enabled =>
                {
                    store.Preferences.EnableDynamicEffects = enabled;
                    store.SavePreferences();
                    onRequestRebuild();
                });
            fxSwitch.Margin = new Thickness(0, 0, 0, 5);
            body.Children.Add(fxSwitch);

            if (store.Preferences.EnableDynamicEffects)
            {
                var fxPreviewRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Margin = new Thickness(0, 0, 0, 8)
                };
                var confettiBtn = CreateSelectChip("✦ 预览录用流光礼花", true, GlassTheme.RankAGoldColor, () =>
                {
                    store.TriggerCelebrationBurst();
                    store.ShowToast("✦ 录用流光礼花预览 · 祝 Paper 篇篇命中！");
                });
                fxPreviewRow.Children.Add(confettiBtn);

                var igniteBtn = CreateSelectChip("🔥 预览冲刺点火扫光", true, GlassTheme.LockAmberColor, () =>
                {
                    onPreviewSprintIgnition();
                    store.ShowToast("🔥 冲刺舱充能扫光预览");
                });
                fxPreviewRow.Children.Add(igniteBtn);
                body.Children.Add(fxPreviewRow);
            }

            // 4. Neutral Notification Toggle & Lead Days (ZERO SE bias!)
            var notifySwitch = GlassTheme.CreatePillSwitch(
                "开启已关注与在研节点系统通知提醒",
                "按提前天数及截稿前 3 小时自动推送本地提醒",
                store.Preferences.NotifyAllWatchedAndRevisions,
                enabled =>
                {
                    store.Preferences.NotifyAllWatchedAndRevisions = enabled;
                    store.SavePreferences();
                    onRequestRebuild();
                });
            notifySwitch.Margin = new Thickness(0, 0, 0, 6.5);
            body.Children.Add(notifySwitch);

            body.Children.Add(SectionLabel("系统通知提前提醒天数"));
            var dayRow = new WrapPanel { Margin = new Thickness(0, 0, 0, 7) };
            foreach (var day in new[] { 30, 14, 7, 3, 1 })
            {
                var on = store.Preferences.ReminderLeadDays.Contains(day);
                var capturedDay = day;
                dayRow.Children.Add(CreateSelectChip($"{day}天", on, GlassTheme.EmeraldColor, () =>
                {
                    if (on) store.Preferences.ReminderLeadDays.Remove(capturedDay);
                    else store.Preferences.ReminderLeadDays.Add(capturedDay);
                    store.Preferences.ReminderLeadDays.Sort((a, b) => b.CompareTo(a));
                    store.SavePreferences();
                    onRequestRebuild();
                }));
            }
            body.Children.Add(dayRow);

            var actionRow = new StackPanel { Orientation = Orientation.Horizontal };
            var testBtn = CreateModeTab("🔔 发送测试通知", true, () =>
            {
                onSendTestNotification("PaperPulse 截稿与放榜脉搏监控已就绪", $"当前最近监控节点：{store.TraySummaryText} · 按 Ctrl+Shift+D 随时唤出");
                store.ShowToast("测试通知已发送至 Windows 系统托盘");
            });
            testBtn.Padding = new Thickness(10, 6, 10, 6);
            testBtn.Margin = new Thickness(0, 0, 8, 0);
            actionRow.Children.Add(testBtn);

            var expBtn = CreateModeTab("📅 导出关注 .ics", false, onExportWatchlistIcs);
            expBtn.Padding = new Thickness(10, 5, 10, 5);
            testBtn.Padding = new Thickness(10, 5, 10, 5);
            actionRow.Children.Add(expBtn);
            actionRow.Margin = new Thickness(0, 0, 0, 7);
            body.Children.Add(actionRow);

            // 5. Cross-Machine Portable Workspace Backup & Restore (Windows <-> macOS)
            body.Children.Add(SectionLabel("科研档案跨机备份与迁移 (Windows ↔ macOS)"));
            var backupRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 2) };
            var exportJsonBtn = CreateModeTab("💾 导出备份 (.json)", true, () =>
            {
                try
                {
                    var json = store.ExportPortableBackupJson();
                    var dlg = new SaveFileDialog
                    {
                        FileName = $"PaperPulse-Backup-{DateTime.Now:yyyy-MM-dd}.json",
                        Filter = "PaperPulse 科研档案备份 (*.json)|*.json"
                    };
                    if (dlg.ShowDialog() == true)
                    {
                        File.WriteAllText(dlg.FileName, json, Encoding.UTF8);
                        store.ShowToast($"已导出完整科研档案至 {Path.GetFileName(dlg.FileName)}");
                    }
                }
                catch (Exception ex)
                {
                    store.ShowToast($"导出备份失败：{ex.Message}");
                }
            });
            exportJsonBtn.Padding = new Thickness(10, 5, 10, 5);
            exportJsonBtn.Margin = new Thickness(0, 0, 8, 0);
            backupRow.Children.Add(exportJsonBtn);

            var importJsonBtn = CreateModeTab("📂 导入恢复备份", false, () =>
            {
                var dlg = new OpenFileDialog
                {
                    Filter = "PaperPulse 科研档案备份 (*.json)|*.json",
                    Title = "选择要恢复的 PaperPulse 备份文件"
                };
                if (dlg.ShowDialog() == true)
                {
                    try
                    {
                        var json = File.ReadAllText(dlg.FileName, Encoding.UTF8);
                        store.ImportPortableBackupJson(json);
                        onRequestRebuild();
                    }
                    catch
                    {
                        store.ShowToast("导入失败：无效的 PaperPulse 备份文件");
                    }
                }
            });
            importJsonBtn.Padding = new Thickness(10, 5, 10, 5);
            backupRow.Children.Add(importJsonBtn);
            body.Children.Add(backupRow);

            outer.Children.Add(new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
                Content = body
            });

            return outer;
        }

        private static TextBlock SectionLabel(string text) => new TextBlock
        {
            Text = text,
            FontFamily = GlassTheme.UiFont,
            FontSize = 11,
            FontWeight = FontWeights.SemiBold,
            Foreground = GlassTheme.TextSecondaryBrush,
            Margin = new Thickness(0, 0, 0, 4)
        };

        private static Border CreateModeTab(string title, bool selected, Action onClick)
        {
            var b = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = selected ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.16) : GlassTheme.WhiteAlpha(0.06),
                BorderBrush = selected ? GlassTheme.AlphaBrush(GlassTheme.EmeraldColor, 0.45) : GlassTheme.WhiteAlpha(0.13),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(6, 5.5, 6, 5.5),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = title,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.8,
                    FontWeight = selected ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = selected ? GlassTheme.EmeraldBrush : GlassTheme.TextPrimaryBrush,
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

        private static Border CreateSelectChip(string title, bool selected, Color tint, Action onClick)
        {
            var tintBrush = GlassTheme.CreateFrozenBrush(tint);
            var b = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = selected ? GlassTheme.AlphaBrush(tint, 0.18) : GlassTheme.WhiteAlpha(0.06),
                BorderBrush = selected ? GlassTheme.AlphaBrush(tint, 0.45) : GlassTheme.WhiteAlpha(0.11),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(7.5, 3.8, 7.5, 3.8),
                Margin = new Thickness(0, 0, 4.5, 4.5),
                Cursor = Cursors.Hand,
                Tag = "Interactive",
                Child = new TextBlock
                {
                    Text = title,
                    FontFamily = GlassTheme.UiFont,
                    FontSize = 10.0,
                    FontWeight = selected ? FontWeights.Bold : FontWeights.Normal,
                    Foreground = selected ? tintBrush : GlassTheme.TextSecondaryBrush
                }
            };
            b.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                onClick();
            };
            return b;
        }

        private static Border CreateGlassTextBox(string initial, string placeholder, Action<string> onChanged)
        {
            var grid = new Grid();
            var ph = new TextBlock
            {
                Text = placeholder,
                FontFamily = GlassTheme.UiFont,
                FontSize = 11.5,
                Foreground = GlassTheme.TextMutedBrush,
                IsHitTestVisible = false,
                Margin = new Thickness(2, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Visibility = string.IsNullOrEmpty(initial) ? Visibility.Visible : Visibility.Collapsed
            };

            var tb = new TextBox
            {
                Text = initial ?? string.Empty,
                FontFamily = GlassTheme.UiFont,
                FontSize = 11.8,
                Foreground = GlassTheme.TextPrimaryBrush,
                CaretBrush = GlassTheme.EmeraldBrush,
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0)
            };
            tb.TextChanged += (_, _) =>
            {
                ph.Visibility = string.IsNullOrEmpty(tb.Text) ? Visibility.Visible : Visibility.Collapsed;
                onChanged(tb.Text);
            };

            grid.Children.Add(ph);
            grid.Children.Add(tb);

            return new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = GlassTheme.WhiteAlpha(0.07),
                BorderBrush = GlassTheme.WhiteAlpha(0.16),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(7.5, 6.5, 7.5, 6.5),
                Child = grid
            };
        }

        private static Border CreateValidatedDateTextBox(DateTime initialDate, Action<DateTime> onValidDate)
        {
            Border? wrapper = null;
            wrapper = CreateGlassTextBox(initialDate.ToString("yyyy-MM-dd"), "YYYY-MM-DD", v =>
            {
                if (DeadlineTimeEngine.ParseDeadlineDate(v, TimeZoneInfo.Local.Id) is { } parsed)
                {
                    onValidDate(parsed.LocalDateTime.Date);
                    if (wrapper != null) wrapper.BorderBrush = GlassTheme.WhiteAlpha(0.16);
                }
                else if (wrapper != null)
                {
                    wrapper.BorderBrush = GlassTheme.AlphaBrush(GlassTheme.UrgentCoralColor, 0.72);
                }
            });
            return wrapper;
        }
    }
}
