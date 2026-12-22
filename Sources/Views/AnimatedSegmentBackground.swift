import AppKit
import QuartzCore
import SwiftUI

/// GPU-composited, continuously rotating ChatGPT-bubble / aurora-style gradient layer.
/// Uses Core Animation (`CABasicAnimation`) so it animates smoothly at full display refresh rate
/// even inside a non-activating floating `NSPanel` when other apps have focus.
final class RotatingAuroraNSView: NSView {
    private let baseLayer = CAGradientLayer()
    private let primaryConicContainer = CALayer()
    private let primaryConicLayer = CAGradientLayer()
    private let secondaryConicContainer = CALayer()
    private let secondaryConicLayer = CAGradientLayer()
    private let orbOrbitLayer = CALayer()
    private let orbGlowLayer = CAGradientLayer()
    private let orbOrbitLayer2 = CALayer()
    private let orbGlowLayer2 = CAGradientLayer()
    private let sheenLayer = CAGradientLayer()

    private var currentColor: CodableColor = CodableColor(hex: 0x7C5CFF)
    private var currentPhaseOffset: Double = 0
    private var currentSpeed: Double = 1.0
    private var currentAnimated: Bool = true
    private var currentOpacity: Double = 1.0
    private var animationsInstalled = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }

    private func setupLayers() {
        wantsLayer = true
        guard let root = layer else { return }
        root.masksToBounds = true

        // 1. Rich solid anchor base gradient
        baseLayer.type = .axial
        baseLayer.startPoint = CGPoint(x: 0, y: 1)
        baseLayer.endPoint = CGPoint(x: 1, y: 0)
        root.addSublayer(baseLayer)

        // 2. Primary rotating 360° conic aurora swirl
        primaryConicLayer.type = .conic
        primaryConicLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        primaryConicLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        primaryConicContainer.addSublayer(primaryConicLayer)
        root.addSublayer(primaryConicContainer)

        // 3. Counter-rotating softer conic swirl (eliminates any pinwheel center artifact and creates organic liquid motion)
        secondaryConicLayer.type = .conic
        secondaryConicLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        secondaryConicLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        secondaryConicLayer.opacity = 0.58
        secondaryConicContainer.addSublayer(secondaryConicLayer)
        root.addSublayer(secondaryConicContainer)

        // 4. Orbiting luminous ChatGPT-style highlight bubbles/orbs
        orbGlowLayer.type = .radial
        orbGlowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        orbGlowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        orbGlowLayer.opacity = 0.80
        orbOrbitLayer.addSublayer(orbGlowLayer)
        root.addSublayer(orbOrbitLayer)

        orbGlowLayer2.type = .radial
        orbGlowLayer2.startPoint = CGPoint(x: 0.5, y: 0.5)
        orbGlowLayer2.endPoint = CGPoint(x: 1.0, y: 1.0)
        orbGlowLayer2.opacity = 0.70
        orbOrbitLayer2.addSublayer(orbGlowLayer2)
        root.addSublayer(orbOrbitLayer2)

        // 5. Subtle specular top gloss + bottom depth
        sheenLayer.type = .axial
        sheenLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        sheenLayer.colors = [
            NSColor.white.withAlphaComponent(0.24).cgColor,
            NSColor.white.withAlphaComponent(0.03).cgColor,
            NSColor.black.withAlphaComponent(0.16).cgColor
        ]
        sheenLayer.locations = [0.0, 0.45, 1.0]
        root.addSublayer(sheenLayer)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && !animationsInstalled {
            installRotationAnimations()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let b = bounds
        let center = CGPoint(x: b.midX, y: b.midY)
        let diagonal = hypot(b.width, b.height)
        let spinnerSize = max(diagonal * 1.45, 180)
        let spinnerBounds = CGRect(x: 0, y: 0, width: spinnerSize, height: spinnerSize)

        baseLayer.frame = b
        sheenLayer.frame = b

        primaryConicContainer.bounds = spinnerBounds
        primaryConicContainer.position = center
        primaryConicLayer.frame = spinnerBounds

        secondaryConicContainer.bounds = spinnerBounds
        secondaryConicContainer.position = CGPoint(x: b.midX + b.width * 0.08, y: b.midY - b.height * 0.06)
        secondaryConicLayer.frame = spinnerBounds

        let orbitDiameter = max(b.width, b.height) * 1.10
        orbOrbitLayer.bounds = CGRect(x: 0, y: 0, width: orbitDiameter, height: orbitDiameter)
        orbOrbitLayer.position = center

        let orbSize = max(b.height * 1.55, 118)
        orbGlowLayer.bounds = CGRect(x: 0, y: 0, width: orbSize, height: orbSize)
        orbGlowLayer.position = CGPoint(x: orbitDiameter * 0.80, y: orbitDiameter * 0.5)

        let orbitDiameter2 = max(b.width, b.height) * 0.95
        orbOrbitLayer2.bounds = CGRect(x: 0, y: 0, width: orbitDiameter2, height: orbitDiameter2)
        orbOrbitLayer2.position = center

        let orbSize2 = max(b.height * 1.35, 102)
        orbGlowLayer2.bounds = CGRect(x: 0, y: 0, width: orbSize2, height: orbSize2)
        orbGlowLayer2.position = CGPoint(x: orbitDiameter2 * 0.22, y: orbitDiameter2 * 0.5)

        CATransaction.commit()

        if !animationsInstalled {
            installRotationAnimations()
        }
    }

    func update(
        color: CodableColor,
        phaseOffset: Double,
        speed: Double,
        isAnimated: Bool,
        opacity: Double
    ) {
        let colorChanged = (color != currentColor)
        let phaseChanged = abs(phaseOffset - currentPhaseOffset) > 0.001
        let speedChanged = abs(speed - currentSpeed) > 0.001
        let animChanged = (isAnimated != currentAnimated)
        let opacityChanged = abs(opacity - currentOpacity) > 0.001

        currentColor = color
        currentPhaseOffset = phaseOffset
        currentSpeed = speed
        currentAnimated = isAnimated
        currentOpacity = opacity

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if colorChanged || !animationsInstalled {
            applyPalette(for: color)
        }

        if opacityChanged || !animationsInstalled {
            layer?.opacity = Float(opacity)
        }

        CATransaction.commit()

        let needsInstall = !animationsInstalled || phaseChanged
        if needsInstall {
            installRotationAnimations()
        } else if speedChanged || animChanged {
            updateAnimationSpeed()
        }
    }

    private func applyPalette(for codableColor: CodableColor) {
        let rgb = codableColor.nsColor.usingColorSpace(.sRGB) ?? codableColor.nsColor
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        func hsb(_ dh: CGFloat, _ sat: CGFloat, _ bri: CGFloat, alpha: CGFloat = 1.0) -> CGColor {
            var nh = (h + dh).truncatingRemainder(dividingBy: 1.0)
            if nh < 0 { nh += 1.0 }
            let ns = min(1.0, max(0.06, sat))
            let nb = min(1.0, max(0.14, bri))
            return NSColor(calibratedHue: nh, saturation: ns, brightness: nb, alpha: alpha).cgColor
        }

        let isNeutral = s < 0.14
        let richSat = isNeutral ? max(0.14, s) : max(0.76, min(0.96, s))
        let baseBri = max(0.52, min(0.88, b))

        // Distinct luminous crests & deep jewel valleys so the rotation is unmistakably vivid & liquid
        let primaryVivid = hsb(0.0, richSat, baseBri)
        let brightCrest = hsb(isNeutral ? 0.04 : 0.09, richSat * 0.62, 1.0)
        let warmPartner = hsb(isNeutral ? 0.07 : 0.15, richSat * 0.94, min(0.95, baseBri * 1.12))
        let deepValley = hsb(isNeutral ? -0.02 : -0.05, min(1.0, richSat * 1.06), max(0.22, baseBri * 0.40))
        let coolPartner = hsb(isNeutral ? -0.06 : -0.13, richSat * 0.95, min(0.92, baseBri * 0.94))
        let highlightCore = hsb(isNeutral ? 0.03 : 0.07, richSat * 0.30, 1.0, alpha: 0.90)
        let highlightEdge = hsb(isNeutral ? 0.03 : 0.07, richSat * 0.65, 0.95, alpha: 0.0)
        let orb2Core = hsb(isNeutral ? -0.05 : -0.14, richSat * 0.75, 1.0, alpha: 0.82)
        let orb2Edge = hsb(isNeutral ? -0.05 : -0.14, richSat * 0.85, 0.85, alpha: 0.0)

        baseLayer.colors = [deepValley, primaryVivid, warmPartner]

        primaryConicLayer.colors = [
            primaryVivid,
            brightCrest,
            warmPartner,
            deepValley,
            coolPartner,
            primaryVivid
        ]
        primaryConicLayer.locations = [0.0, 0.18, 0.38, 0.62, 0.82, 1.0]

        secondaryConicLayer.colors = [
            coolPartner,
            deepValley,
            brightCrest,
            primaryVivid,
            warmPartner,
            coolPartner
        ]
        secondaryConicLayer.locations = [0.0, 0.24, 0.48, 0.70, 0.88, 1.0]

        orbGlowLayer.colors = [highlightCore, highlightEdge]
        orbGlowLayer.locations = [0.0, 1.0]

        orbGlowLayer2.colors = [orb2Core, orb2Edge]
        orbGlowLayer2.locations = [0.0, 1.0]
    }

    private func installRotationAnimations() {
        animationsInstalled = true

        primaryConicContainer.removeAnimation(forKey: "auroraRotatePrimary")
        secondaryConicContainer.removeAnimation(forKey: "auroraRotateSecondary")
        orbOrbitLayer.removeAnimation(forKey: "auroraOrbit")
        orbOrbitLayer2.removeAnimation(forKey: "auroraOrbit2")

        let primaryAnim = CABasicAnimation(keyPath: "transform.rotation.z")
        primaryAnim.fromValue = currentPhaseOffset
        primaryAnim.toValue = currentPhaseOffset + (.pi * 2.0)
        primaryAnim.duration = 6.8
        primaryAnim.repeatCount = .infinity
        primaryAnim.isRemovedOnCompletion = false
        primaryConicContainer.add(primaryAnim, forKey: "auroraRotatePrimary")

        let secondaryAnim = CABasicAnimation(keyPath: "transform.rotation.z")
        secondaryAnim.fromValue = -currentPhaseOffset * 1.3
        secondaryAnim.toValue = (-currentPhaseOffset * 1.3) - (.pi * 2.0)
        secondaryAnim.duration = 10.4
        secondaryAnim.repeatCount = .infinity
        secondaryAnim.isRemovedOnCompletion = false
        secondaryConicContainer.add(secondaryAnim, forKey: "auroraRotateSecondary")

        let orbAnim = CABasicAnimation(keyPath: "transform.rotation.z")
        orbAnim.fromValue = currentPhaseOffset * 0.7
        orbAnim.toValue = (currentPhaseOffset * 0.7) + (.pi * 2.0)
        orbAnim.duration = 5.4
        orbAnim.repeatCount = .infinity
        orbAnim.isRemovedOnCompletion = false
        orbOrbitLayer.add(orbAnim, forKey: "auroraOrbit")

        let orbAnim2 = CABasicAnimation(keyPath: "transform.rotation.z")
        orbAnim2.fromValue = -currentPhaseOffset * 0.9
        orbAnim2.toValue = (-currentPhaseOffset * 0.9) - (.pi * 2.0)
        orbAnim2.duration = 7.9
        orbAnim2.repeatCount = .infinity
        orbAnim2.isRemovedOnCompletion = false
        orbOrbitLayer2.add(orbAnim2, forKey: "auroraOrbit2")

        updateAnimationSpeed()
    }

    private func updateAnimationSpeed() {
        let targetSpeed: Float = currentAnimated ? Float(max(0.15, currentSpeed)) : 0.0
        for animatedLayer in [primaryConicContainer, secondaryConicContainer, orbOrbitLayer, orbOrbitLayer2] {
            let currentLayerSpeed = animatedLayer.speed
            if abs(currentLayerSpeed - targetSpeed) < 0.001 { continue }

            // Preserve current visual angle seamlessly when changing speed or pausing/resuming
            let now = CACurrentMediaTime()
            if currentLayerSpeed == 0 && targetSpeed > 0 {
                let pausedTime = animatedLayer.timeOffset
                animatedLayer.speed = targetSpeed
                animatedLayer.timeOffset = 0
                animatedLayer.beginTime = 0
                let timeSincePause = animatedLayer.convertTime(now, from: nil) - pausedTime
                animatedLayer.beginTime = timeSincePause
            } else if targetSpeed == 0 && currentLayerSpeed > 0 {
                let pausedTime = animatedLayer.convertTime(now, from: nil)
                animatedLayer.speed = 0
                animatedLayer.timeOffset = pausedTime
            } else {
                let currentLocalTime = animatedLayer.convertTime(now, from: nil)
                animatedLayer.speed = targetSpeed
                let newLocalTime = animatedLayer.convertTime(now, from: nil)
                animatedLayer.timeOffset += (currentLocalTime - newLocalTime)
            }
        }
    }
}

struct AnimatedAuroraGradientView: NSViewRepresentable {
    let baseColor: CodableColor
    let phaseOffset: Double
    let speed: Double
    let isAnimated: Bool
    let opacity: Double

    func makeNSView(context: Context) -> RotatingAuroraNSView {
        let view = RotatingAuroraNSView(frame: .zero)
        view.update(
            color: baseColor,
            phaseOffset: phaseOffset,
            speed: speed,
            isAnimated: isAnimated,
            opacity: opacity
        )
        return view
    }

    func updateNSView(_ nsView: RotatingAuroraNSView, context: Context) {
        nsView.update(
            color: baseColor,
            phaseOffset: phaseOffset,
            speed: speed,
            isAnimated: isAnimated,
            opacity: opacity
        )
    }
}

extension View {
    @ViewBuilder
    func styledSegmentSurface(
        codableColor: CodableColor,
        phaseOffset: Double,
        tintOpacity: Double,
        backgroundMode: SegmentBackgroundMode,
        gradientSpeed: Double,
        animateGradients: Bool,
        cornerRadius: CGFloat,
        isDropTarget: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let color = codableColor.swiftUIColor

        switch backgroundMode {
        case .solidAnimatedGradient:
            self
                .background {
                    AnimatedAuroraGradientView(
                        baseColor: codableColor,
                        phaseOffset: phaseOffset,
                        speed: gradientSpeed,
                        isAnimated: animateGradients,
                        opacity: 1.0
                    )
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isDropTarget ? 0.95 : 0.58),
                                    .white.opacity(isDropTarget ? 0.72 : 0.24),
                                    .black.opacity(0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: isDropTarget ? 2.4 : 1.1
                        )
                )
                .shadow(color: color.opacity(isDropTarget ? 0.62 : 0.38), radius: isDropTarget ? 20 : 14, y: 6)
                .shadow(color: .black.opacity(0.32), radius: 14, y: 7)

        case .liquidGlassGradient:
            let baseGlass: Glass = Glass.regular
                .tint(color.opacity(tintOpacity * 0.60))
                .interactive(true)

            self
                .background {
                    AnimatedAuroraGradientView(
                        baseColor: codableColor,
                        phaseOffset: phaseOffset,
                        speed: gradientSpeed,
                        isAnimated: animateGradients,
                        opacity: min(0.74, max(0.26, tintOpacity * 1.25))
                    )
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
                .glassEffect(baseGlass, in: shape)
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isDropTarget ? 0.95 : 0.50),
                                    color.opacity(isDropTarget ? 0.95 : 0.60),
                                    .white.opacity(0.18)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: isDropTarget ? 2.2 : 1.0
                        )
                )
                .shadow(color: color.opacity(isDropTarget ? 0.52 : 0.28), radius: isDropTarget ? 18 : 12, y: 5)
                .shadow(color: .black.opacity(0.26), radius: 14, y: 7)

        case .liquidGlassRegular, .liquidGlassClear:
            let rawGlass: Glass = (backgroundMode == .liquidGlassClear) ? .clear : .regular
            let baseGlass: Glass = rawGlass
                .tint(color.opacity(tintOpacity))
                .interactive(true)

            self
                .background(
                    shape
                        .fill(
                            LinearGradient(
                                colors: [
                                    color.opacity(tintOpacity * 0.42),
                                    color.opacity(tintOpacity * 0.18)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .glassEffect(baseGlass, in: shape)
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isDropTarget ? 0.95 : 0.46),
                                    color.opacity(isDropTarget ? 0.95 : 0.55),
                                    .white.opacity(0.18)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: isDropTarget ? 2.2 : 1.0
                        )
                )
                .shadow(color: color.opacity(isDropTarget ? 0.50 : 0.24), radius: isDropTarget ? 18 : 12, y: 5)
                .shadow(color: .black.opacity(0.24), radius: 14, y: 7)
        }
    }
}
