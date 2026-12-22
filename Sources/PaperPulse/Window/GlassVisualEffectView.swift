import SwiftUI
import AppKit
import PaperPulseCore

// MARK: - MacBook Taptic Trackpad Haptic Feedback Engine

@MainActor
public enum HapticEngine {
    private static var lastTickTime: TimeInterval = 0

    /// 磁吸落锁、贴边吸附或展开/收起时的物理对齐清脆震动
    public static func alignmentClick() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTickTime > 0.045 else { return }
        lastTickTime = now
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// 划过年份柱状图、勾选冲刺 Checklist 或切换分段时的细腻刻度反馈
    public static func subtleTick() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTickTime > 0.055 else { return }
        lastTickTime = now
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

// MARK: - Design Tokens (Xiaohongshu Floating Glass V2 Optical System)

private struct UseInWindowGlassPreviewKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    var useInWindowGlassPreview: Bool {
        get { self[UseInWindowGlassPreviewKey.self] }
        set { self[UseInWindowGlassPreviewKey.self] = newValue }
    }
}

public enum GlassTheme {
    /// 兼容旧路径离线渲染开关（推荐优先通过 SwiftUI Environment `\.useInWindowGlassPreview` 局部注入）
    public nonisolated(unsafe) static var useInWindowPreviewMaterial: Bool = false

    /// 主翡翠绿高亮色
    public static let emerald = Color(red: 0.494, green: 0.906, blue: 0.529)      // #7EE787
    public static let emeraldDeep = Color(red: 0.180, green: 0.627, blue: 0.263)  // #2EA043
    public static let emeraldGlow = Color(red: 0.36, green: 0.86, blue: 0.44)

    /// CCF 等级语义微色标与光学预警色
    public static let rankAGold = Color(red: 0.961, green: 0.725, blue: 0.373)    // #F5B95F
    public static let rankBEmerald = Color(red: 0.494, green: 0.906, blue: 0.529) // #7EE787
    public static let rankCCyan = Color(red: 0.475, green: 0.753, blue: 1.000)    // #79C0FF
    public static let urgentCoral = Color(red: 1.000, green: 0.495, blue: 0.435)  // #FF7E6F
    public static let lockAmber = Color(red: 0.988, green: 0.765, blue: 0.282)    // #FCC348

    /// 高对比度光学文本层级（确保亮色/深色壁纸下均满足 ≥ 4.5:1 WCAG AA 阅读对比度）
    public static let textPrimary = Color.white.opacity(0.97)
    public static let textSecondary = Color.white.opacity(0.78)
    public static let textMuted = Color.white.opacity(0.60)

    /// 专业无回弹指数减速动效曲线（Ease-Out-Quint）
    public static var quintOutAnimation: Animation {
        .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.34)
    }

    public static func rankColor(_ rank: CCFRank) -> Color {
        switch rank {
        case .A: return rankAGold
        case .B: return rankBEmerald
        case .C: return rankCCyan
        case .N: return textSecondary
        }
    }
}

// MARK: - Interactive Glass Frame Reporting for Click-Through Hit-Testing

public struct InteractiveGlassRectsKey: PreferenceKey {
    public static var defaultValue: [CGRect] = []
    public static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

public struct DomainPopoverButtonRectKey: PreferenceKey {
    public static var defaultValue: CGRect = .zero
    public static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty {
            value = next
        }
    }
}

public struct DomainPopoverMenuRectKey: PreferenceKey {
    public static var defaultValue: CGRect = .zero
    public static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty {
            value = next
        }
    }
}

// MARK: - True Behind-Window Desktop Wallpaper Blur (Per-Island NSVisualEffectView)

public struct BehindWindowBlurView: NSViewRepresentable {
    public var cornerRadius: CGFloat

    public init(cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .hudWindow
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        if nsView.layer?.cornerRadius != cornerRadius {
            nsView.layer?.cornerRadius = cornerRadius
            nsView.layer?.cornerCurve = .continuous
        }
    }
}

// MARK: - Optical Frosted Micro-Grain Texture (Eliminates Washed-Out Look on White Wallpapers)

public struct FrostedMicroGrainOverlay: View {
    public init() {}

    public var body: some View {
        Canvas { context, size in
            // Fast deterministic micro-speckle scatter for subtle physical frosted glass feel
            var seed: UInt64 = 0x9E3779B97F4A7C15
            let cols = Int(size.width / 11)
            let rows = Int(size.height / 11)
            guard cols > 0, rows > 0 else { return }

            for r in 0..<rows {
                for c in 0..<cols {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let jx = CGFloat((seed >> 16) & 0xFF) / 255.0 * 10.0
                    let jy = CGFloat((seed >> 24) & 0xFF) / 255.0 * 10.0
                    let bright = ((seed >> 32) & 1) == 0
                    let pt = CGRect(x: CGFloat(c) * 11.0 + jx, y: CGFloat(r) * 11.0 + jy, width: 1.0, height: 1.0)
                    context.fill(
                        Path(pt),
                        with: .color(bright ? Color.white.opacity(0.022) : Color.black.opacity(0.024))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Floating Frosted Glass Island Container

public struct GlassIslandContainer<Content: View>: View {
    public let cornerRadius: CGFloat
    public let darkness: Double
    public let accentRimColor: Color?
    public let trackHitRect: Bool
    @Environment(\.colorScheme) private var envScheme
    @Environment(\.useInWindowGlassPreview) private var envUseInWindowPreview
    @Environment(\.panelInteractionState) private var envInteractionState
    @ViewBuilder public let content: () -> Content

    public init(
        cornerRadius: CGFloat = 20,
        darkness: Double = 0.42,
        accentRimColor: Color? = nil,
        trackHitRect: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.darkness = darkness
        self.accentRimColor = accentRimColor
        self.trackHitRect = trackHitRect
        self.content = content
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        // Adaptive contrast boost when system is in light appearance
        let effectiveDarkness = min(0.82, darkness + (envScheme == .light ? 0.12 : 0.0))
        let rimTint = accentRimColor ?? GlassTheme.emerald

        content()
            .background(
                ZStack {
                    if envUseInWindowPreview || GlassTheme.useInWindowPreviewMaterial {
                        shape.fill(.ultraThinMaterial)
                    } else {
                        BehindWindowBlurView(cornerRadius: cornerRadius)
                    }

                    // Warm-neutral smoked glass fill
                    shape.fill(
                        Color(red: 0.062, green: 0.068, blue: 0.078)
                            .opacity(effectiveDarkness)
                    )

                    // Top-left specular light refraction + micro-grain texture
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.11),
                                Color.white.opacity(0.025),
                                Color.clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    FrostedMicroGrainOverlay()
                }
            )
            .clipShape(shape)
            .overlay(
                // 1pt cut-glass specular edge stroke
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.40), location: 0.0),
                            .init(color: Color.white.opacity(0.14), location: 0.36),
                            .init(color: Color.white.opacity(0.07), location: 0.72),
                            .init(color: rimTint.opacity(0.26), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
            )
            .overlay(
                Group {
                    if let state = envInteractionState, trackHitRect {
                        IslandOpticalEffectsOverlay(
                            interactionState: state,
                            cornerRadius: cornerRadius,
                            rimTint: rimTint
                        )
                    }
                }
            )
            .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 6)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: InteractiveGlassRectsKey.self,
                        value: trackHitRect ? [geo.frame(in: .named("WindowCanvas"))] : []
                    )
                }
            )
    }
}

// MARK: - Rank Pill & Count Badge Micro-Components

public struct CCFRankBadge: View {
    public let rank: CCFRank
    public init(rank: CCFRank) { self.rank = rank }

    public var body: some View {
        let color = GlassTheme.rankColor(rank)
        Text(rank.rawValue)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(color)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(
                Capsule(style: .continuous)
                    .fill(color.opacity(0.16))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(color.opacity(0.42), lineWidth: 0.8)
            )
    }
}

public struct EmeraldCountBadge: View {
    public let count: Int
    public var isUrgent: Bool = false

    public init(count: Int, isUrgent: Bool = false) {
        self.count = count
        self.isUrgent = isUrgent
    }

    public var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isUrgent ? Color.white : Color(red: 0.04, green: 0.14, blue: 0.06))
                .padding(.horizontal, 5.5)
                .padding(.vertical, 1.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(isUrgent ? GlassTheme.urgentCoral : GlassTheme.emerald)
                )
        }
    }
}

// MARK: - Tactile Press Button Style, Custom Non-Activating Glass Pill Switch & Multi-Line Flow Wrap Layout

public struct GlassPressButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 专为 `.nonactivatingPanel` 定制的翡翠绿光学胶囊开关（彻底解决原生 AppKit NSSwitch 在非激活桌面悬浮窗内丢失翡翠绿着色、把开启态误渲染为灰色关闭态的视觉缺陷）
public struct GlassPillSwitch: View {
    public let title: String
    public let subtitle: String?
    @Binding public var isOn: Bool
    public var titleFont: Font

    public init(
        title: String,
        subtitle: String? = nil,
        isOn: Binding<Bool>,
        titleFont: Font = .system(size: 12, weight: .medium)
    ) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
        self.titleFont = titleFont
    }

    public var body: some View {
        Button {
            HapticEngine.subtleTick()
            withAnimation(GlassTheme.quintOutAnimation) {
                isOn.toggle()
            }
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(titleFont)
                        .foregroundStyle(GlassTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(GlassTheme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 6)

                ZStack {
                    Capsule(style: .continuous)
                        .fill(isOn ? GlassTheme.emerald.opacity(0.88) : Color.white.opacity(0.14))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    isOn ? GlassTheme.emerald : Color.white.opacity(0.24),
                                    lineWidth: 0.85
                                )
                        )
                        .frame(width: 34, height: 19)
                        .shadow(color: isOn ? GlassTheme.emerald.opacity(0.32) : .clear, radius: 4, x: 0, y: 1)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 15, height: 15)
                        .shadow(color: Color.black.opacity(0.28), radius: 2, x: 0, y: 1)
                        .offset(x: isOn ? 7.2 : -7.2)
                }
                .animation(GlassTheme.quintOutAnimation, value: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "已开启" : "已关闭")
    }
}

/// 自适应多行芯片流式折行布局（确保 Plan B 转投接力等芯片在固定宽度卡片与高清分享图中完整换行展示、绝不右缘裁切）
public struct CompactFlowWrapLayout: Layout {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat

    public init(horizontalSpacing: CGFloat = 5.5, verticalSpacing: CGFloat = 5.0) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let subSize = subview.sizeThatFits(.unspecified)
            if currentX > 0 && (currentX + subSize.width > maxWidth) {
                usedWidth = max(usedWidth, currentX - horizontalSpacing)
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            currentX += subSize.width + horizontalSpacing
            rowHeight = max(rowHeight, subSize.height)
        }
        if currentX > 0 {
            usedWidth = max(usedWidth, currentX - horizontalSpacing)
        }
        let finalWidth = maxWidth.isFinite ? maxWidth : usedWidth
        return CGSize(width: finalWidth, height: currentY + rowHeight)
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let subSize = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && (currentX + subSize.width > bounds.maxX + 0.5) {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(subSize)
            )
            currentX += subSize.width + horizontalSpacing
            rowHeight = max(rowHeight, subSize.height)
        }
    }
}
