import Foundation
import CoreGraphics

// MARK: - Deterministic Multi-Monitor Screen Resolution, Summon & Seam Protection Engine

public struct MonitorBoundsSnapshot: Equatable, Sendable {
    public let id: String
    public let fullFrame: CGRect
    public let visibleFrame: CGRect

    public init(id: String, fullFrame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.fullFrame = fullFrame
        self.visibleFrame = visibleFrame
    }
}

public enum MenuBarSummonAction: Equatable, Sendable {
    case hideToMenuBar
    case summonToScreen(targetScreenID: String, shouldRelocate: Bool, shouldRaiseAboveWindows: Bool)
}

public enum MultiMonitorPlacementEngine {

    /// 计算点到矩形的平方欧氏距离（点在矩形内部或恰好落在 maxX/maxY 边界像素上时距离均为 0，彻底解决 macOS 顶栏 Fitts 定律鼠标顶到 y == maxY 时 CGRect.contains 返回 false 的盲区）
    public static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(0, max(rect.minX - point.x, point.x - rect.maxX))
        let dy = max(0, max(rect.minY - point.y, point.y - rect.maxY))
        return dx * dx + dy * dy
    }

    /// 根据全局鼠标坐标定位所属或最近的显示器（兼容多屏上下堆叠时的顶栏边界 y == lower.maxY == upper.minY）
    public static func resolveScreen(
        forPoint point: CGPoint,
        in screens: [MonitorBoundsSnapshot],
        preferTopEdgeOwnerOnTie: Bool = true
    ) -> MonitorBoundsSnapshot? {
        guard !screens.isEmpty else { return nil }

        var best: MonitorBoundsSnapshot?
        var bestDist: CGFloat = .greatestFiniteMagnitude

        for screen in screens {
            let d = squaredDistance(from: point, to: screen.fullFrame)
            if d < bestDist - 0.001 {
                bestDist = d
                best = screen
            } else if abs(d - bestDist) <= 0.001, let currentBest = best {
                // 上下拼接双屏时，若点击位于下屏顶部菜单栏边界（y ≈ lower.fullFrame.maxY），优先归属顶边贴近该点的显示器
                if preferTopEdgeOwnerOnTie {
                    let curTopDiff = abs(point.y - currentBest.fullFrame.maxY)
                    let candTopDiff = abs(point.y - screen.fullFrame.maxY)
                    if candTopDiff < curTopDiff {
                        best = screen
                    }
                }
            }
        }
        return best
    }

    /// 计算透明大画布（676×690）内真正可见的毛玻璃主岛在全局屏幕坐标系中的精确矩形（AppKit 左下角原点）
    public static func visibleMainIslandRectAppKit(
        windowOrigin: CGPoint,
        canvasSize: CGSize,
        horizontalPad: CGFloat,
        topPad: CGFloat = 14,
        islandWidth: CGFloat,
        islandHeight: CGFloat,
        flipDetailToLeft: Bool,
        isEdgeTucked: Bool
    ) -> CGRect {
        let winMaxY = windowOrigin.y + canvasSize.height
        if isEdgeTucked {
            let handleW: CGFloat = 18
            let handleH: CGFloat = 132
            let minX = flipDetailToLeft
                ? (windowOrigin.x + canvasSize.width - handleW)
                : windowOrigin.x
            let maxY = winMaxY - 160
            return CGRect(x: minX, y: maxY - handleH, width: handleW, height: handleH)
        }

        let minX: CGFloat = flipDetailToLeft
            ? (windowOrigin.x + canvasSize.width - horizontalPad - islandWidth)
            : (windowOrigin.x + horizontalPad)
        let maxY = winMaxY - topPad
        return CGRect(x: minX, y: maxY - islandHeight, width: islandWidth, height: islandHeight)
    }

    /// 根据可见毛玻璃主岛（而非 676pt 透明外框！）的实际可见面积与距离匹配所属屏幕
    public static func resolveScreen(
        forVisibleIsland islandRect: CGRect,
        in screens: [MonitorBoundsSnapshot]
    ) -> MonitorBoundsSnapshot? {
        guard !screens.isEmpty else { return nil }

        var bestOverlapScreen: MonitorBoundsSnapshot?
        var bestOverlapArea: CGFloat = 0

        for screen in screens {
            let inter = islandRect.intersection(screen.visibleFrame)
            if !inter.isNull && !inter.isEmpty {
                let area = inter.width * inter.height
                if area > bestOverlapArea {
                    bestOverlapArea = area
                    bestOverlapScreen = screen
                }
            }
        }
        if let bestOverlapScreen {
            return bestOverlapScreen
        }

        let center = CGPoint(x: islandRect.midX, y: islandRect.midY)
        return screens.min { a, b in
            squaredDistance(from: center, to: a.visibleFrame) < squaredDistance(from: center, to: b.visibleFrame)
        }
    }

    /// 判断可见毛玻璃主岛是否清晰完整地处于目标显示器的可用工作区内（默认至少 82% 面积可见）
    public static func isIslandClearlyVisible(
        islandRect: CGRect,
        on targetScreen: MonitorBoundsSnapshot,
        minimumFraction: CGFloat = 0.82
    ) -> Bool {
        let totalArea = max(1, islandRect.width * islandRect.height)
        let inter = islandRect.intersection(targetScreen.visibleFrame)
        guard !inter.isNull && !inter.isEmpty else { return false }
        let visibleArea = inter.width * inter.height
        return (visibleArea / totalArea) >= minimumFraction
    }

    /// 决定点击某块屏幕顶部状态栏或按下全局快捷键时的精确动作：
    /// - 若面板当前在另一块显示器、已隐藏、已缩回侧边、部分滑出屏幕外、或处于「钉在桌面壁纸层」被常规窗口遮挡，则一律【召唤并迁移到当前点击的屏幕最前】而非误隐藏！
    public static func decideSummonOrHide(
        isPanelVisible: Bool,
        isEdgeTucked: Bool,
        pinMode: WindowPinMode,
        isTemporarilyRaisedAboveWindows: Bool,
        currentIslandRect: CGRect,
        targetScreen: MonitorBoundsSnapshot
    ) -> MenuBarSummonAction {
        let clearlyOnTarget = isIslandClearlyVisible(islandRect: currentIslandRect, on: targetScreen)
        let needsRaiseForDesktopPin = (pinMode == .desktopPinned && !isTemporarilyRaisedAboveWindows)

        if !isPanelVisible || isEdgeTucked || !clearlyOnTarget || needsRaiseForDesktopPin {
            let shouldRelocate = !clearlyOnTarget || isEdgeTucked
            return .summonToScreen(
                targetScreenID: targetScreen.id,
                shouldRelocate: shouldRelocate,
                shouldRaiseAboveWindows: pinMode == .desktopPinned
            )
        }
        return .hideToMenuBar
    }

    /// 计算将面板召唤、恢复或热插拔迁移到目标显示器时的安全窗口原点（100% 保证顶栏不被菜单栏遮挡、主岛及展开详情卡不溢出屏幕）
    public static func computeSafeWindowOriginAppKit(
        currentWindowOrigin: CGPoint,
        previousScreen: MonitorBoundsSnapshot?,
        targetScreen: MonitorBoundsSnapshot,
        canvasSize: CGSize,
        horizontalPad: CGFloat,
        topPad: CGFloat = 14,
        dockedEdgeGap: CGFloat = 6,
        islandWidth: CGFloat,
        islandHeight: CGFloat,
        hasOpenDetailCard: Bool,
        detailCardTotalSpan: CGFloat = 330,
        edgeDockSide: EdgeDockSide,
        currentFlipDetailToLeft: Bool
    ) -> (origin: CGPoint, flipDetailToLeft: Bool) {
        let vis = targetScreen.visibleFrame
        var flip = currentFlipDetailToLeft

        // 1. 垂直坐标计算：支持跨屏按比例映射，并严格保证可见主岛顶部绝不钻入系统菜单栏下方
        let targetY: CGFloat = {
            var candidateY = currentWindowOrigin.y
            if let prev = previousScreen, prev.id != targetScreen.id, prev.visibleFrame.height > 100 {
                let prevIslandTop = currentWindowOrigin.y + canvasSize.height - topPad
                let topRatio = (prev.visibleFrame.maxY - prevIslandTop) / prev.visibleFrame.height
                let clampedRatio = min(max(0.02, topRatio), 0.45)
                let newIslandTop = vis.maxY - clampedRatio * vis.height
                candidateY = newIslandTop + topPad - canvasSize.height
            }
            // AppKit Y bounds for windowOrigin.y so island [winY + canvasH - topPad - islandH, winY + canvasH - topPad] fits inside vis
            let maxOriginY = vis.maxY - dockedEdgeGap + topPad - canvasSize.height
            let minOriginY = vis.minY + dockedEdgeGap + islandHeight + topPad - canvasSize.height
            if minOriginY > maxOriginY {
                // 小分辨率屏幕（如 13 寸高缩放比）：优先锁定顶部在菜单栏下方，绝不遮挡拖拽头栏
                return maxOriginY
            }
            return min(max(minOriginY, candidateY), maxOriginY)
        }()

        // 2. 水平坐标计算：区分贴边模式与自由悬浮模式
        switch edgeDockSide {
        case .left:
            flip = false
            let x = vis.minX + dockedEdgeGap - horizontalPad
            return (CGPoint(x: x, y: targetY), flip)

        case .right:
            flip = true
            let x = vis.maxX - dockedEdgeGap - (canvasSize.width - horizontalPad)
            return (CGPoint(x: x, y: targetY), flip)

        case .none:
            var candidateIslandMinX: CGFloat
            let currentIsland = visibleMainIslandRectAppKit(
                windowOrigin: currentWindowOrigin,
                canvasSize: canvasSize,
                horizontalPad: horizontalPad,
                topPad: topPad,
                islandWidth: islandWidth,
                islandHeight: islandHeight,
                flipDetailToLeft: flip,
                isEdgeTucked: false
            )

            if let prev = previousScreen, prev.id != targetScreen.id, prev.visibleFrame.width > islandWidth {
                let availPrev = max(1, prev.visibleFrame.width - islandWidth)
                let availTarget = max(0, vis.width - islandWidth - 2 * dockedEdgeGap)
                let ratioX = min(max(0, (currentIsland.minX - prev.visibleFrame.minX) / availPrev), 1)
                candidateIslandMinX = vis.minX + dockedEdgeGap + ratioX * availTarget
            } else if isIslandClearlyVisible(islandRect: currentIsland, on: targetScreen, minimumFraction: 0.98) {
                candidateIslandMinX = currentIsland.minX
            } else {
                // 默认就近停靠在目标屏幕右上或左上舒适可视区（macOS 状态栏位于右上，优先按当前朝向就近落位）
                candidateIslandMinX = flip
                    ? (vis.maxX - islandWidth - 18)
                    : (vis.minX + 18)
            }

            candidateIslandMinX = min(
                max(vis.minX + dockedEdgeGap, candidateIslandMinX),
                max(vis.minX + dockedEdgeGap, vis.maxX - dockedEdgeGap - islandWidth)
            )

            let islandCenter = candidateIslandMinX + islandWidth * 0.5
            if abs(islandCenter - vis.midX) > 36 {
                flip = islandCenter > vis.midX
            }

            // 若当前展开了 318pt 详情副卡（窄竖屏 / Sidecar 场景），微调主岛 X 使主副双岛均不被屏幕边缘裁切
            if hasOpenDetailCard && vis.width >= (islandWidth + detailCardTotalSpan + 2 * dockedEdgeGap) {
                if flip {
                    let detailMinX = candidateIslandMinX - detailCardTotalSpan
                    if detailMinX < vis.minX + dockedEdgeGap {
                        candidateIslandMinX += (vis.minX + dockedEdgeGap - detailMinX)
                    }
                } else {
                    let detailMaxX = candidateIslandMinX + islandWidth + detailCardTotalSpan
                    if detailMaxX > vis.maxX - dockedEdgeGap {
                        candidateIslandMinX -= (detailMaxX - (vis.maxX - dockedEdgeGap))
                    }
                }
            }

            let finalWinX: CGFloat = flip
                ? (candidateIslandMinX + islandWidth + horizontalPad - canvasSize.width)
                : (candidateIslandMinX - horizontalPad)

            return (CGPoint(x: finalWinX, y: targetY), flip)
        }
    }

    /// 多屏内侧拼接缝防误触检测：严格双侧限幅，彻底杜绝鼠标在相邻另一块屏幕上移动时导致贴边感应条误触发或无限抽搐
    public static func evaluateTuckedEdgeCursorZone(
        cursor: CGPoint,
        dockedScreenVisibleFrame vis: CGRect,
        side: EdgeDockSide,
        flipDetailToLeft: Bool,
        handleVerticalRange: ClosedRange<CGFloat>
    ) -> (shouldAnticipate: Bool, shouldUntuck: Bool) {
        let expandedY = (handleVerticalRange.lowerBound - 16)...(handleVerticalRange.upperBound + 16)
        guard expandedY.contains(cursor.y) else {
            return (false, false)
        }

        let isRight = (side == .right) || (side == .none && flipDetailToLeft)
        if isRight {
            let inwardDist = vis.maxX - cursor.x
            // inwardDist in [-8, 44]: 允许向拼接缝外侧最多容差 8pt，严禁跨入右侧相邻屏幕深处触发！
            let anticipate = inwardDist >= -8 && inwardDist <= 44
            let untuck = handleVerticalRange.contains(cursor.y) && inwardDist >= -4 && inwardDist <= 10
            return (anticipate, untuck)
        } else {
            let inwardDist = cursor.x - vis.minX
            let anticipate = inwardDist >= -8 && inwardDist <= 44
            let untuck = handleVerticalRange.contains(cursor.y) && inwardDist >= -4 && inwardDist <= 10
            return (anticipate, untuck)
        }
    }
}
