import Foundation

// MARK: - Cross-Platform Deterministic Motion Curves, Live ECG Pulse & Foil Confetti Physics

public struct CelebrationParticleSeed: Sendable, Equatable {
    public let index: Int
    public let originXNorm: Double     // 0.15 ... 0.85
    public let originYNorm: Double     // 0.28 ... 0.52
    public let velocityX: Double       // pt/s
    public let velocityY: Double       // pt/s (negative = upward launch)
    public let gravity: Double         // pt/s^2
    public let drag: Double            // air resistance factor
    public let spinSpeed: Double       // rad/s
    public let flutterSpeed: Double    // rad/s (3D ribbon tumble)
    public let initialPhase: Double    // rad
    public let width: Double           // pt
    public let height: Double          // pt
    public let colorKind: Int          // 0: Emerald, 1: CCF-A Gold, 2: Cyan Spark, 3: Warm Pearl
    public let isSparkCircle: Bool
}

public struct CelebrationParticleFrame: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let rotationRadians: Double
    public let tumbleScaleX: Double
    public let opacity: Double
}

public enum MotionEffectsMath {
    public static let celebrationDuration: Double = 1.48
    public static let ignitionSweepDuration: Double = 0.82

    @inlinable
    public static func clamp01(_ value: Double) -> Double {
        min(1.0, max(0.0, value))
    }

    /// 专业无回弹指数减速曲线 Ease-Out-Quint: 1 - (1 - t)^5
    @inlinable
    public static func easeOutQuint(_ t: Double) -> Double {
        let c = clamp01(t)
        let inv = 1.0 - c
        return 1.0 - (inv * inv * inv * inv * inv)
    }

    /// 干脆利落的数字翻牌与激光扫光曲线 Ease-Out-Expo
    @inlinable
    public static func easeOutExpo(_ t: Double) -> Double {
        let c = clamp01(t)
        return c >= 1.0 ? 1.0 : 1.0 - pow(2.0, -10.0 * c)
    }

    /// 计算水平切线三次贝塞尔曲线 B(t) 上的精确坐标（用于历年录用率趋势折线与激光引导光点 100% 贴合）
    public static func horizontalTangentBezierPoint(
        p0X: Double,
        p0Y: Double,
        p1X: Double,
        p1Y: Double,
        t: Double
    ) -> (x: Double, y: Double) {
        let u = clamp01(t)
        let inv = 1.0 - u
        let midX = (p0X + p1X) * 0.5
        let inv2 = inv * inv
        let inv3 = inv2 * inv
        let u2 = u * u
        let u3 = u2 * u

        let x = inv3 * p0X + 3.0 * inv2 * u * midX + 3.0 * inv * u2 * midX + u3 * p1X
        let y = inv3 * p0Y + 3.0 * inv2 * u * p0Y + 3.0 * inv * u2 * p1Y + u3 * p1Y
        return (x, y)
    }

    /// 在多段水平切线三次贝塞尔趋势线上按全局进度 progress ∈ [0, 1] 采样精确光点坐标
    public static func sparklineBezierPoint(
        points: [(x: Double, y: Double)],
        progress: Double
    ) -> (x: Double, y: Double)? {
        guard !points.isEmpty else { return nil }
        if points.count == 1 { return points[0] }
        let p = clamp01(progress)
        let scaled = Double(points.count - 1) * p
        let segIdx = min(max(0, Int(floor(scaled))), points.count - 2)
        let localT = scaled - Double(segIdx)
        let a = points[segIdx]
        let b = points[segIdx + 1]
        return horizontalTangentBezierPoint(p0X: a.x, p0Y: a.y, p1X: b.x, p1Y: b.y, t: localT)
    }

    /// 计算归一化心电图（P-Q-R-S-T）波形纵坐标（输入 xNorm ∈ [0, 1]，输出 y ∈ [-1.0, 1.0]，负值为向上波峰）
    public static func ecgNormalizedY(at xNorm: Double) -> Double {
        let x = clamp01(xNorm)
        // P wave (gentle pre-beat bump around 0.22)
        let pWave = -0.18 * exp(-pow((x - 0.22) / 0.045, 2.0))
        // Q dip (sharp downward notch around 0.36)
        let qDip = 0.22 * exp(-pow((x - 0.36) / 0.018, 2.0))
        // R spike (tall signature pulse peak around 0.43)
        let rPeak = -0.96 * exp(-pow((x - 0.43) / 0.024, 2.0))
        // S trough (sharp rebound dip around 0.50)
        let sDip = 0.48 * exp(-pow((x - 0.50) / 0.022, 2.0))
        // T wave (secondary recovery crest around 0.70)
        let tWave = -0.28 * exp(-pow((x - 0.70) / 0.058, 2.0))
        return max(-1.0, min(1.0, pWave + qDip + rPeak + sDip + tWave))
    }

    /// 计算示波器荧光扫描头在 sampleX 处的余辉亮度（0.0 ... 1.0），产生前沿高亮、尾部指数衰减的真实示波器质感
    public static func ecgPhosphorIntensity(sampleX: Double, headPhase: Double, tailLength: Double = 0.42) -> Double {
        let s = clamp01(sampleX)
        let h = headPhase - floor(headPhase)
        var distBehind = h - s
        if distBehind < 0 {
            distBehind += 1.0
        }
        guard distBehind <= tailLength else { return 0.0 }
        let norm = 1.0 - (distBehind / max(0.01, tailLength))
        return norm * norm
    }

    /// 根据当前紧迫状态返回心电扫描周期（秒）：常态 2.6s，7天内临期 1.65s，冲刺舱开启 1.12s
    public static func ecgCycleDuration(isSprinting: Bool, hasUrgentDeadline: Bool) -> Double {
        if isSprinting { return 1.12 }
        if hasUrgentDeadline { return 1.65 }
        return 2.60
    }

    /// 生成确定性且富有层次感的 38 颗翡翠绿 + CCF-A 鎏金流光微粒种子
    public static func generateCelebrationSeeds(count: Int = 38, burstToken: Int = 1) -> [CelebrationParticleSeed] {
        let total = max(8, count)
        var state: UInt64 = 0x5050_554C_5345_2026 ^ (UInt64(bitPattern: Int64(burstToken)) &* 0x9E37_79B9_7F4A_7C15)

        func nextUnit() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 16) & 0xFFFF) / 65535.0
        }

        var seeds: [CelebrationParticleSeed] = []
        seeds.reserveCapacity(total)

        for i in 0..<total {
            // Dual-fountain spread across upper-middle glass area
            let originX = 0.22 + nextUnit() * 0.56
            let originY = 0.30 + nextUnit() * 0.18
            let spreadAngle = (-Double.pi * 0.5) + (nextUnit() - 0.5) * (Double.pi * 0.78)
            let speed = 135.0 + nextUnit() * 195.0
            let vx = cos(spreadAngle) * speed
            let vy = sin(spreadAngle) * speed - 35.0
            let gravity = 280.0 + nextUnit() * 110.0
            let drag = 1.45 + nextUnit() * 0.85
            let spin = (nextUnit() - 0.5) * 9.5
            let flutter = 6.0 + nextUnit() * 8.5
            let phase = nextUnit() * Double.pi * 2.0
            let isCircle = (i % 4 == 0)
            let w = isCircle ? (3.6 + nextUnit() * 2.4) : (6.0 + nextUnit() * 3.6)
            let h = isCircle ? w : (3.0 + nextUnit() * 2.0)

            // Weighted toward Emerald (#7EE787) and CCF-A Gold (#F5B95F)
            let colorRoll = i % 7
            let colorKind: Int
            switch colorRoll {
            case 0, 2, 5: colorKind = 0 // Emerald
            case 1, 4: colorKind = 1    // CCF-A Gold
            case 3: colorKind = 2       // Cyan Spark
            default: colorKind = 3      // Warm Pearl
            }

            seeds.append(
                CelebrationParticleSeed(
                    index: i,
                    originXNorm: originX,
                    originYNorm: originY,
                    velocityX: vx,
                    velocityY: vy,
                    gravity: gravity,
                    drag: drag,
                    spinSpeed: spin,
                    flutterSpeed: flutter,
                    initialPhase: phase,
                    width: w,
                    height: h,
                    colorKind: colorKind,
                    isSparkCircle: isCircle
                )
            )
        }
        return seeds
    }

    /// 计算单颗粒子在 elapsed 秒（0 ... celebrationDuration）时的空间位置、3D 翻转缩放与透明度
    public static func evaluateParticle(
        _ seed: CelebrationParticleSeed,
        elapsed: Double,
        canvasWidth: Double,
        canvasHeight: Double
    ) -> CelebrationParticleFrame? {
        guard elapsed >= 0, elapsed <= celebrationDuration else { return nil }
        let progress = elapsed / celebrationDuration

        // Exponential air-drag displacement + gentle gravity settle
        let dragFactor = (1.0 - exp(-seed.drag * elapsed)) / seed.drag
        let startX = seed.originXNorm * canvasWidth
        let startY = seed.originYNorm * canvasHeight

        let x = startX + seed.velocityX * dragFactor + sin(elapsed * 3.4 + seed.initialPhase) * 6.5
        let y = startY + seed.velocityY * dragFactor + 0.5 * seed.gravity * elapsed * elapsed

        let rot = seed.initialPhase + seed.spinSpeed * elapsed
        let tumble = max(0.22, abs(cos(seed.flutterSpeed * elapsed + seed.initialPhase)))

        // Crisp pop-in (0..0.08), sustained shimmer, smooth fade-out (0.58..1.0)
        let fadeIn = min(1.0, progress / 0.07)
        let fadeOut = progress < 0.58 ? 1.0 : max(0.0, 1.0 - ((progress - 0.58) / 0.42))
        let opacity = fadeIn * (fadeOut * fadeOut)

        return CelebrationParticleFrame(
            x: x,
            y: y,
            rotationRadians: rot,
            tumbleScaleX: seed.isSparkCircle ? 1.0 : tumble,
            opacity: opacity
        )
    }
}

// MARK: - Anti-Jitter Hover Handoff & Detail Transition Policy (Shared 1:1 Across macOS & Windows)

public struct DetailChoreographyDecision: Sendable, Equatable {
    /// 是否执行整张详情卡从透明+偏移滑入的三段式入场动效（仅当详情卡此前未展开时为 true；已展开跨行滑移时必须为 false 以杜绝整卡闪烁跳变）
    public let shouldPlayFullCardEntrance: Bool
    /// 已展开状态下跨行切换时，是否仅对折线/柱状图做柔和原位过渡
    public let shouldGlideChartInPlace: Bool
}

public enum HoverTransitionPolicy {
    /// 行与行之间滑移交接的防闪烁保护窗口（毫秒）：在此窗口内从第 2 行滑向第 1 行绝不经过 `nil` 空态
    public static let rowHandoffGraceMilliseconds: Int = 55
    /// 鼠标离开列表与详情卡双岛后的临时预览收起延迟（毫秒）
    public static let transientDetailDismissMilliseconds: Int = 140

    public static func decideDetailChoreography(
        previousChoreographedItemID: String?,
        newItemID: String,
        wasDetailCardVisible: Bool,
        dynamicEffectsEnabled: Bool
    ) -> DetailChoreographyDecision {
        guard dynamicEffectsEnabled else {
            return DetailChoreographyDecision(
                shouldPlayFullCardEntrance: false,
                shouldGlideChartInPlace: false
            )
        }
        guard previousChoreographedItemID != newItemID else {
            return DetailChoreographyDecision(
                shouldPlayFullCardEntrance: false,
                shouldGlideChartInPlace: false
            )
        }
        if wasDetailCardVisible {
            return DetailChoreographyDecision(
                shouldPlayFullCardEntrance: false,
                shouldGlideChartInPlace: true
            )
        }
        return DetailChoreographyDecision(
            shouldPlayFullCardEntrance: true,
            shouldGlideChartInPlace: false
        )
    }

    public static func shouldClearHoveredKeyAfterGrace(
        currentHoveredKey: String?,
        exitedKey: String
    ) -> Bool {
        currentHoveredKey == exitedKey
    }

    public static func shouldDismissTransientDetail(
        hasPinnedItem: Bool,
        currentHoveredRowID: String?,
        isCursorInsideDetailCard: Bool
    ) -> Bool {
        !hasPinnedItem && currentHoveredRowID == nil && !isCursorInsideDetailCard
    }
}
