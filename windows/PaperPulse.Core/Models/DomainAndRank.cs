using System;
using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace PaperPulse.Core.Models
{
    /// <summary>
    /// CCF 推荐国际学术会议和期刊的全部 10 大计算机学科领域（严格按 CCF 官方目录 1–10 顺序排列）
    /// </summary>
    [JsonConverter(typeof(JsonStringEnumConverter))]
    public enum CCFDomain
    {
        DS,
        NW,
        SC,
        SE,
        DB,
        CT,
        CG,
        AI,
        HI,
        MX
    }

    [JsonConverter(typeof(JsonStringEnumConverter))]
    public enum CCFRank
    {
        A = 0,
        B = 1,
        C = 2,
        N = 3
    }

    [JsonConverter(typeof(JsonStringEnumConverter))]
    public enum MilestoneKind
    {
        AbstractDeadline,
        PaperDeadline,
        RebuttalDeadline,
        DecisionNotification,
        SpecialIssue,
        JournalFirst,
        RollingJournal,
        PersonalRevision
    }

    [JsonConverter(typeof(JsonStringEnumConverter))]
    public enum WindowPinMode
    {
        AlwaysOnTop,
        DesktopPinned,
        HotkeyOverlay
    }

    [JsonConverter(typeof(JsonStringEnumConverter))]
    public enum EdgeDockSide
    {
        None,
        Left,
        Right
    }

    public enum SidebarSection
    {
        Overview,
        Notifications,
        Conferences,
        Journals,
        Revisions
    }

    public static class DomainAndRankExtensions
    {
        public static readonly CCFDomain[] AllDomains = new[]
        {
            CCFDomain.DS, CCFDomain.NW, CCFDomain.SC, CCFDomain.SE, CCFDomain.DB,
            CCFDomain.CT, CCFDomain.CG, CCFDomain.AI, CCFDomain.HI, CCFDomain.MX
        };

        public static readonly CCFRank[] StandardTiers = new[]
        {
            CCFRank.A, CCFRank.B, CCFRank.C
        };

        public static readonly SidebarSection[] AllSections = new[]
        {
            SidebarSection.Overview,
            SidebarSection.Notifications,
            SidebarSection.Conferences,
            SidebarSection.Journals,
            SidebarSection.Revisions
        };

        public static bool TryParseDomain(string? raw, out CCFDomain domain)
        {
            if (!string.IsNullOrWhiteSpace(raw) &&
                Enum.TryParse<CCFDomain>(raw.Trim(), ignoreCase: true, out var parsed))
            {
                domain = parsed;
                return true;
            }
            domain = CCFDomain.MX;
            return false;
        }

        public static CCFRank ParseRank(string? raw, CCFRank fallback = CCFRank.N)
        {
            if (!string.IsNullOrWhiteSpace(raw) &&
                Enum.TryParse<CCFRank>(raw.Trim(), ignoreCase: true, out var parsed))
            {
                return parsed;
            }
            return fallback;
        }

        public static string ShortName(this CCFDomain domain) => domain switch
        {
            CCFDomain.DS => "体系结构/系统",
            CCFDomain.NW => "计算机网络",
            CCFDomain.SC => "网络安全",
            CCFDomain.SE => "软件工程",
            CCFDomain.DB => "数据库/挖掘",
            CCFDomain.CT => "计算机理论",
            CCFDomain.CG => "图形学/多媒体",
            CCFDomain.AI => "人工智能",
            CCFDomain.HI => "人机交互",
            CCFDomain.MX => "交叉/综合/新兴",
            _ => "交叉/综合/新兴"
        };

        public static string FullName(this CCFDomain domain) => domain switch
        {
            CCFDomain.DS => "计算机体系结构 / 并行与分布计算 / 存储系统",
            CCFDomain.NW => "计算机网络",
            CCFDomain.SC => "网络与信息安全",
            CCFDomain.SE => "软件工程 / 系统软件 / 程序设计语言",
            CCFDomain.DB => "数据库 / 数据挖掘 / 内容检索",
            CCFDomain.CT => "计算机科学理论",
            CCFDomain.CG => "计算机图形学与多媒体",
            CCFDomain.AI => "人工智能",
            CCFDomain.HI => "人机交互与普适计算",
            CCFDomain.MX => "交叉 / 综合 / 新兴",
            _ => "交叉 / 综合 / 新兴"
        };

        public static string RepresentativeVenueAbbr(this CCFDomain domain) => domain switch
        {
            CCFDomain.DS => "ASPLOS",
            CCFDomain.NW => "SIGCOMM",
            CCFDomain.SC => "CCS",
            CCFDomain.SE => "ICSE",
            CCFDomain.DB => "SIGMOD",
            CCFDomain.CT => "STOC",
            CCFDomain.CG => "SIGGRAPH",
            CCFDomain.AI => "NeurIPS",
            CCFDomain.HI => "CHI",
            CCFDomain.MX => "WWW",
            _ => "WWW"
        };

        public static string BadgeText(this CCFRank rank) => rank switch
        {
            CCFRank.A => "CCF A",
            CCFRank.B => "CCF B",
            CCFRank.C => "CCF C",
            _ => "Non-CCF"
        };

        public static string Label(this MilestoneKind kind) => kind switch
        {
            MilestoneKind.AbstractDeadline => "摘要截稿",
            MilestoneKind.PaperDeadline => "全文截稿",
            MilestoneKind.RebuttalDeadline => "Rebuttal",
            MilestoneKind.DecisionNotification => "录用放榜",
            MilestoneKind.SpecialIssue => "特刊征稿",
            MilestoneKind.JournalFirst => "Journal-First",
            MilestoneKind.RollingJournal => "常年滚动",
            MilestoneKind.PersonalRevision => "科研工作",
            _ => "截稿节点"
        };

        public static string Glyph(this MilestoneKind kind) => kind switch
        {
            MilestoneKind.AbstractDeadline => "✎",
            MilestoneKind.PaperDeadline => "➤",
            MilestoneKind.RebuttalDeadline => "⇄",
            MilestoneKind.DecisionNotification => "🔔",
            MilestoneKind.SpecialIssue => "✦",
            MilestoneKind.JournalFirst => "⑂",
            MilestoneKind.RollingJournal => "📖",
            MilestoneKind.PersonalRevision => "✍",
            _ => "•"
        };

        public static string Title(this WindowPinMode mode) => mode switch
        {
            WindowPinMode.AlwaysOnTop => "全局悬浮置顶",
            WindowPinMode.DesktopPinned => "钉在桌面底层",
            WindowPinMode.HotkeyOverlay => "仅快捷键/托盘唤出",
            _ => "全局悬浮置顶"
        };

        public static string Subtitle(this WindowPinMode mode) => mode switch
        {
            WindowPinMode.AlwaysOnTop => "始终悬浮于普通窗口之上，随时悬停查看",
            WindowPinMode.DesktopPinned => "置于普通应用窗口底层，写代码时不挡视线",
            WindowPinMode.HotkeyOverlay => "平时隐藏，按 Ctrl+Shift+D 或点系统托盘唤出",
            _ => ""
        };

        public static string SectionTitle(this SidebarSection section) => section switch
        {
            SidebarSection.Overview => "近期紧急 & 关注",
            SidebarSection.Notifications => "放榜 & Rebuttal",
            SidebarSection.Conferences => "CCF 会议截稿",
            SidebarSection.Journals => "核心期刊 & 特刊",
            SidebarSection.Revisions => "我的工作 & 投稿历程",
            _ => ""
        };

        public static string SectionGlyph(this SidebarSection section) => section switch
        {
            SidebarSection.Overview => "⊞",
            SidebarSection.Notifications => "🔔",
            SidebarSection.Conferences => "🏛",
            SidebarSection.Journals => "📚",
            SidebarSection.Revisions => "✎",
            _ => "•"
        };
    }
}
