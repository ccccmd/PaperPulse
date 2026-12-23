import SwiftUI
import AppKit
import PaperPulseCore

// MARK: - Environment Injection for Zero-Boilerplate Per-Island Optical Tracking

private struct PanelInteractionStateEnvKey: EnvironmentKey {
    static let defaultValue: PanelInteractionState? = nil
}

public extension EnvironmentValues {
    var panelInteractionState: PanelInteractionState? {
        get { self[PanelInteractionStateEnvKey.self] }
        set { self[PanelInteractionStateEnvKey.self] = newValue }
    }
}

// MARK: - 1. Live Cybernetic ECG Oscilloscope Pulse Badge (0% CPU when hidden or reduced-motion)

public struct LiveECGPulseBadgeView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState
    public var size: CGFloat = 28
    public var cornerRadius: CGFloat = 9

    public init(
        store: CCFDataStore,
        interactionState: PanelInteractionState,
        size: CGFloat = 28,
        cornerRadius: CGFloat = 9
    ) {
        self.store = store
        self.interactionState = interactionState
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let isSprinting = store.activeSprint != nil
        let hasUrgent = store.urgentBadgeCount > 0
        let accent: Color = isSprinting
            ? GlassTheme.lockAmber
            : (hasUrgent ? GlassTheme.urgentCoral : GlassTheme.emerald)
        let cycle = MotionEffectsMath.ecgCycleDuration(isSprinting: isSprinting, hasUrgentDeadline: hasUrgent)
        let animate = interactionState.shouldRunAmbientMotion

        TimelineView(.animation(minimumInterval: 1.0 / 45.0, paused: !animate)) { timeline in
            let phase: Double = {
                if let fixed = interactionState.fixedMotionSnapshotPhase {
                    return fixed
                }
                if !animate {
                    return 0.56
                }
                let t = timeline.date.timeIntervalSinceReferenceDate
                return (t / cycle).truncatingRemainder(dividingBy: 1.0)
            }()

            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.05, green: 0.11, blue: 0.08),
                                Color(red: 0.03, green: 0.05, blue: 0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(accent.opacity(0.14))
                    )

                Canvas { ctx, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let padX: CGFloat = 3.2
                    let midY = h * 0.56
                    let amp = h * 0.36
                    let usableW = max(4.0, w - padX * 2.0)
                    let steps = 40

                    // 1. Subtle baseline trace
                    var basePath = Path()
                    for i in 0...steps {
                        let u = Double(i) / Double(steps)
                        let x = padX + CGFloat(u) * usableW
                        let y = midY + CGFloat(MotionEffectsMath.ecgNormalizedY(at: u)) * amp
                        if i == 0 {
                            basePath.move(to: CGPoint(x: x, y: y))
                        } else {
                            basePath.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    ctx.stroke(
                        basePath,
                        with: .color(accent.opacity(0.26)),
                        style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round)
                    )

                    // 2. Traveling glowing phosphor trail
                    for i in 0..<steps {
                        let u0 = Double(i) / Double(steps)
                        let u1 = Double(i + 1) / Double(steps)
                        let intensity = MotionEffectsMath.ecgPhosphorIntensity(
                            sampleX: (u0 + u1) * 0.5,
                            headPhase: phase,
                            tailLength: 0.46
                        )
                        guard intensity > 0.03 else { continue }

                        var seg = Path()
                        seg.move(to: CGPoint(
                            x: padX + CGFloat(u0) * usableW,
                            y: midY + CGFloat(MotionEffectsMath.ecgNormalizedY(at: u0)) * amp
                        ))
                        seg.addLine(to: CGPoint(
                            x: padX + CGFloat(u1) * usableW,
                            y: midY + CGFloat(MotionEffectsMath.ecgNormalizedY(at: u1)) * amp
                        ))

                        // Outer phosphor bloom
                        ctx.stroke(
                            seg,
                            with: .color(accent.opacity(0.42 * intensity)),
                            style: StrokeStyle(lineWidth: 3.1, lineCap: .round)
                        )
                        // Bright inner core
                        ctx.stroke(
                            seg,
                            with: .color(intensity > 0.72 ? Color.white.opacity(0.95) : accent.opacity(0.95 * intensity)),
                            style: StrokeStyle(lineWidth: 1.65, lineCap: .round)
                        )
                    }

                    // 3. Leading phosphor spark dot
                    let headX = padX + CGFloat(phase) * usableW
                    let headY = midY + CGFloat(MotionEffectsMath.ecgNormalizedY(at: phase)) * amp
                    let haloRect = CGRect(x: headX - 3.6, y: headY - 3.6, width: 7.2, height: 7.2)
                    ctx.fill(Path(ellipseIn: haloRect), with: .color(accent.opacity(0.45)))
                    let coreRect = CGRect(x: headX - 1.5, y: headY - 1.5, width: 3.0, height: 3.0)
                    ctx.fill(Path(ellipseIn: coreRect), with: .color(Color.white))
                }
            }
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(accent.opacity(0.52), lineWidth: 0.9)
            )
            .shadow(color: accent.opacity(0.24), radius: 4, x: 0, y: 1)
        }
    }
}

// MARK: - 2. Per-Island Cursor-Tracked Specular Rim Refraction & Sprint Ignition Comet Sweep

public struct IslandOpticalEffectsOverlay: View {
    @ObservedObject public var interactionState: PanelInteractionState
    @ObservedObject private var cursorOptics: CursorOpticsState
    public let cornerRadius: CGFloat
    public let rimTint: Color

    public init(interactionState: PanelInteractionState, cornerRadius: CGFloat, rimTint: Color) {
        self.interactionState = interactionState
        self.cursorOptics = interactionState.cursorOptics
        self.cornerRadius = cornerRadius
        self.rimTint = rimTint
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        GeometryReader { geo in
            let islandFrame = geo.frame(in: .named("WindowCanvas"))
            let w = max(1.0, islandFrame.width)
            let h = max(1.0, islandFrame.height)

            ZStack {
                // Effect A: Cursor-tracked surface foil sheen + 1.35pt cut-glass rim spotlight (zero idle ticks, isolated from list!)
                if interactionState.isDynamicEffectsEnabled,
                   let cursor = cursorOptics.cursorCanvasPoint,
                   islandFrame.insetBy(dx: -140, dy: -140).contains(cursor) {
                    let localX = cursor.x - islandFrame.minX
                    let localY = cursor.y - islandFrame.minY
                    let unitCenter = UnitPoint(x: localX / w, y: localY / h)

                    shape
                        .fill(
                            RadialGradient(
                                colors: [
                                    rimTint.opacity(0.105),
                                    Color.white.opacity(0.045),
                                    Color.clear
                                ],
                                center: unitCenter,
                                startRadius: 2,
                                endRadius: 165
                            )
                        )

                    shape
                        .strokeBorder(
                            RadialGradient(
                                colors: [
                                    Color.white.opacity(0.88),
                                    rimTint.opacity(0.68),
                                    Color.clear
                                ],
                                center: unitCenter,
                                startRadius: 1,
                                endRadius: 130
                            ),
                            lineWidth: 1.4
                        )
                }

                // Effect B: Sprint Ignition / 5-of-5 Checklist All-Clear 360-degree Traveling Comet Beam
                if interactionState.isDynamicEffectsEnabled,
                   let ignitionStart = interactionState.activeIgnitionStart {
                    let beamColor = interactionState.activeIgnitionIsEmerald ? GlassTheme.emerald : GlassTheme.lockAmber

                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        let elapsed = timeline.date.timeIntervalSince(ignitionStart)
                        if elapsed >= 0 && elapsed <= MotionEffectsMath.ignitionSweepDuration {
                            let p = elapsed / MotionEffectsMath.ignitionSweepDuration
                            let eased = MotionEffectsMath.easeOutQuint(p)
                            let fade = p < 0.65 ? 1.0 : max(0.0, 1.0 - (p - 0.65) / 0.35)
                            let angle = Angle.degrees(eased * 360.0 - 90.0)

                            ZStack {
                                shape
                                    .fill(beamColor.opacity(0.11 * sin(p * .pi)))

                                shape
                                    .strokeBorder(
                                        AngularGradient(
                                            stops: [
                                                .init(color: .clear, location: 0.0),
                                                .init(color: beamColor.opacity(0.25 * fade), location: 0.72),
                                                .init(color: beamColor.opacity(0.92 * fade), location: 0.93),
                                                .init(color: Color.white.opacity(0.98 * fade), location: 0.99),
                                                .init(color: .clear, location: 1.0)
                                            ],
                                            center: .center,
                                            angle: angle
                                        ),
                                        lineWidth: 1.95
                                    )
                                    .shadow(color: beamColor.opacity(0.55 * fade), radius: 6)
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 3. 60fps Paper Accepted Celebration Foil Confetti & Golden Shockwave Canvas

public struct CelebrationConfettiCanvasView: View {
    @ObservedObject public var interactionState: PanelInteractionState

    public init(interactionState: PanelInteractionState) {
        self.interactionState = interactionState
    }

    public var body: some View {
        let fixedElapsed = interactionState.fixedCelebrationSnapshotElapsed
        let startDate = interactionState.activeCelebrationStart

        if fixedElapsed != nil || startDate != nil {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: fixedElapsed != nil)) { timeline in
                let elapsed: Double = {
                    if let fixedElapsed { return fixedElapsed }
                    guard let startDate else { return 99.0 }
                    return timeline.date.timeIntervalSince(startDate)
                }()

                if elapsed >= 0 && elapsed <= MotionEffectsMath.celebrationDuration {
                    Canvas { ctx, size in
                        // 1. Subtle expanding emerald-gold celebration shockwave ring (0 .. 0.55s)
                        if elapsed < 0.55 {
                            let rp = elapsed / 0.55
                            let easedR = MotionEffectsMath.easeOutExpo(rp)
                            let radius = CGFloat(24.0 + easedR * 145.0)
                            let cx = size.width * 0.5
                            let cy = size.height * 0.36
                            let ringRect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
                            ctx.stroke(
                                Path(ellipseIn: ringRect),
                                with: .color(GlassTheme.rankAGold.opacity((1.0 - rp) * 0.45)),
                                lineWidth: CGFloat(2.2 * (1.0 - rp * 0.6))
                            )
                        }

                        // 2. 38 3D-tumbling metallic foil ribbons & glowing spark orbs
                        for seed in interactionState.activeCelebrationSeeds {
                            guard let frame = MotionEffectsMath.evaluateParticle(
                                seed,
                                elapsed: elapsed,
                                canvasWidth: Double(size.width),
                                canvasHeight: Double(size.height)
                            ), frame.opacity > 0.01 else {
                                continue
                            }

                            let color = particleColor(kind: seed.colorKind)
                            ctx.drawLayer { layer in
                                layer.translateBy(x: CGFloat(frame.x), y: CGFloat(frame.y))
                                layer.rotate(by: .radians(frame.rotationRadians))
                                layer.scaleBy(x: CGFloat(frame.tumbleScaleX), y: 1.0)

                                let w = CGFloat(seed.width)
                                let h = CGFloat(seed.height)
                                let rect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)

                                if seed.isSparkCircle {
                                    let glowRect = rect.insetBy(dx: -1.8, dy: -1.8)
                                    layer.fill(Path(ellipseIn: glowRect), with: .color(color.opacity(frame.opacity * 0.38)))
                                    layer.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(frame.opacity * 0.95)))
                                } else {
                                    let path = Path(roundedRect: rect, cornerRadius: 1.4)
                                    layer.fill(path, with: .color(color.opacity(frame.opacity * 0.94)))
                                }
                            }
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func particleColor(kind: Int) -> Color {
        switch kind {
        case 0: return GlassTheme.emerald
        case 1: return GlassTheme.rankAGold
        case 2: return GlassTheme.rankCCyan
        default: return Color.white
        }
    }
}
