import Foundation

/// CCF 推荐国际学术会议和期刊的全部 10 大计算机学科领域（按 CCF 官方目录 1–10 顺序排列）
public enum CCFDomain: String, Codable, CaseIterable, Identifiable, Sendable {
    case DS = "DS"
    case NW = "NW"
    case SC = "SC"
    case SE = "SE"
    case DB = "DB"
    case CT = "CT"
    case CG = "CG"
    case AI = "AI"
    case HI = "HI"
    case MX = "MX"

    public var id: String { rawValue }

    public var shortName: String {
        switch self {
        case .DS: return "体系结构/系统"
        case .NW: return "计算机网络"
        case .SC: return "网络安全"
        case .SE: return "软件工程"
        case .DB: return "数据库/挖掘"
        case .CT: return "计算机理论"
        case .CG: return "图形学/多媒体"
        case .AI: return "人工智能"
        case .HI: return "人机交互"
        case .MX: return "交叉/综合/新兴"
        }
    }

    public var fullName: String {
        switch self {
        case .DS: return "计算机体系结构 / 并行与分布计算 / 存储系统"
        case .NW: return "计算机网络"
        case .SC: return "网络与信息安全"
        case .SE: return "软件工程 / 系统软件 / 程序设计语言"
        case .DB: return "数据库 / 数据挖掘 / 内容检索"
        case .CT: return "计算机科学理论"
        case .CG: return "计算机图形学与多媒体"
        case .AI: return "人工智能"
        case .HI: return "人机交互与普适计算"
        case .MX: return "交叉 / 综合 / 新兴"
        }
    }

    public var symbolName: String {
        switch self {
        case .DS: return "cpu"
        case .NW: return "network"
        case .SC: return "lock.shield"
        case .SE: return "chevron.left.forwardslash.chevron.right"
        case .DB: return "cylinder.split.1x2"
        case .CT: return "function"
        case .CG: return "cube.transparent"
        case .AI: return "sparkles"
        case .HI: return "hand.point.up.braille"
        case .MX: return "atom"
        }
    }

    /// 各学科方向代表性 CCF-A 旗舰会议/期刊（用于动态无偏见快捷预设）
    public var representativeVenueAbbr: String {
        switch self {
        case .DS: return "ASPLOS"
        case .NW: return "SIGCOMM"
        case .SC: return "CCS"
        case .SE: return "ICSE"
        case .DB: return "SIGMOD"
        case .CT: return "STOC"
        case .CG: return "SIGGRAPH"
        case .AI: return "NeurIPS"
        case .HI: return "CHI"
        case .MX: return "WWW"
        }
    }
}

/// CCF 等级 (A / B / C / N)
public enum CCFRank: String, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case A = "A"
    case B = "B"
    case C = "C"
    case N = "N"

    public var id: String { rawValue }

    public var sortOrder: Int {
        switch self {
        case .A: return 0
        case .B: return 1
        case .C: return 2
        case .N: return 3
        }
    }

    public static func < (lhs: CCFRank, rhs: CCFRank) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }

    public static var standardTiers: [CCFRank] { [.A, .B, .C] }

    public var badgeText: String {
        switch self {
        case .A: return "CCF A"
        case .B: return "CCF B"
        case .C: return "CCF C"
        case .N: return "Non-CCF"
        }
    }
}

/// 学术监控节点类型
public enum MilestoneKind: String, Codable, Sendable {
    case abstractDeadline
    case paperDeadline
    case rebuttalDeadline
    case decisionNotification
    case specialIssue
    case journalFirst
    case rollingJournal
    case personalRevision

    public var label: String {
        switch self {
        case .abstractDeadline: return "摘要截稿"
        case .paperDeadline: return "全文截稿"
        case .rebuttalDeadline: return "Rebuttal"
        case .decisionNotification: return "录用放榜"
        case .specialIssue: return "特刊征稿"
        case .journalFirst: return "Journal-First"
        case .rollingJournal: return "常年滚动"
        case .personalRevision: return "科研工作"
        }
    }

    public var symbolName: String {
        switch self {
        case .abstractDeadline: return "doc.text"
        case .paperDeadline: return "paperplane.fill"
        case .rebuttalDeadline: return "bubble.left.and.bubble.right.fill"
        case .decisionNotification: return "bell.badge.fill"
        case .specialIssue: return "sparkles.rectangle.stack"
        case .journalFirst: return "arrow.triangle.merge"
        case .rollingJournal: return "book.closed.fill"
        case .personalRevision: return "pencil.and.outline"
        }
    }
}

/// 悬浮毛玻璃窗口在 macOS 桌面上的停靠层级模式
public enum WindowPinMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case alwaysOnTop = "alwaysOnTop"
    case desktopPinned = "desktopPinned"
    case hotkeyOverlay = "hotkeyOverlay"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .alwaysOnTop: return "全局悬浮置顶"
        case .desktopPinned: return "钉在桌面壁纸层"
        case .hotkeyOverlay: return "仅快捷键/状态栏唤出"
        }
    }

    public var subtitle: String {
        switch self {
        case .alwaysOnTop: return "始终悬浮于普通窗口之上，随时悬停查看"
        case .desktopPinned: return "嵌入桌面图标层之上，写代码时不挡窗口"
        case .hotkeyOverlay: return "平时隐藏，按 ⌘⇧D 或点顶部状态栏唤出"
        }
    }
}

/// 屏幕左右边缘磁吸停靠方位
public enum EdgeDockSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "none"
    case left = "left"
    case right = "right"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "自由悬浮"
        case .left: return "左侧贴边吸附"
        case .right: return "右侧贴边吸附"
        }
    }
}
