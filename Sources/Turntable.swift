import AppKit
import SwiftUI

/// Sizes and positions of the turntable's parts at normal size, from the turntable's top left corner.
enum Deck {
    static let size = CGSize(width: 280, height: 250)
    static let center = CGPoint(x: 126, y: 130)
    static let platterRadius: CGFloat = 114
    static let recordRadius: CGFloat = 108
    static let labelRadius: CGFloat = 42
    static let pivot = CGPoint(x: 248, y: 38)
    static let armLength: CGFloat = 140

    static func scaled(_ point: CGPoint, by scale: CGFloat) -> CGPoint {
        CGPoint(x: point.x * scale, y: point.y * scale)
    }

    /// How far the needle is from the record's center at each point.
    private static let restRadius: CGFloat = 122
    private static let firstGroove: CGFloat = 100
    private static let lastGroove: CGFloat = 50

    /// Tonearm angle for a playback progress of 0 to 1, or its resting angle when nil.
    /// Zero points straight down; positive swings in over the record.
    static func armAngle(progress: Double?) -> Angle {
        var radius = restRadius
        if let progress {
            radius = firstGroove + (lastGroove - firstGroove) * CGFloat(min(max(progress, 0), 1))
        }
        let dx = pivot.x - center.x
        let dy = center.y - pivot.y
        let distance = (dx * dx + dy * dy).squareRoot()
        let cosine = (distance * distance + armLength * armLength - radius * radius)
            / (2 * distance * armLength)
        return Angle(radians: Double(atan2(dx, dy) - acos(cosine)))
    }
}

/// The platter with a record on it. The record turns while `isSpinning`; the light on it stays still.
struct RecordView: View {
    var artwork: NSImage?
    var isSpinning: Bool
    var scale: CGFloat

    private var shouldSpin: Bool {
        isSpinning && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(
                    colors: [Color(white: 0.78), Color(white: 0.36)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .frame(width: Deck.platterRadius * 2 * scale, height: Deck.platterRadius * 2 * scale)
                .shadow(color: .black.opacity(0.5), radius: 7 * scale, x: 0, y: 4 * scale)
            vinyl
            SpinningLabel(artwork: artwork, isSpinning: shouldSpin)
                .frame(width: Deck.labelRadius * 2 * scale, height: Deck.labelRadius * 2 * scale)
            Circle()
                .fill(Color(white: 0.85))
                .frame(width: 7 * scale, height: 7 * scale)
                .shadow(color: .black.opacity(0.6), radius: scale, x: 0, y: scale)
        }
    }

    private var vinyl: some View {
        ZStack {
            Circle().fill(Color(white: 0.06))
            Canvas { context, size in
                let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                for groove in stride(from: Deck.labelRadius + 6, to: Deck.recordRadius - 3, by: 2.5) {
                    let radius = groove * scale
                    let circle = CGRect(
                        x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2
                    )
                    context.stroke(Path(ellipseIn: circle), with: .color(.white.opacity(0.07)), lineWidth: 0.7 * scale)
                }
            }
            Circle().fill(AngularGradient(
                stops: [
                    .init(color: .white.opacity(0), location: 0.04),
                    .init(color: .white.opacity(0.24), location: 0.12),
                    .init(color: .white.opacity(0), location: 0.20),
                    .init(color: .white.opacity(0), location: 0.54),
                    .init(color: .white.opacity(0.24), location: 0.62),
                    .init(color: .white.opacity(0), location: 0.70)
                ],
                center: .center
            ))
        }
        .frame(width: Deck.recordRadius * 2 * scale, height: Deck.recordRadius * 2 * scale)
    }
}

/// The record's label. Core Animation turns it, so the app does no work for each frame.
private struct SpinningLabel: NSViewRepresentable {
    var artwork: NSImage?
    var isSpinning: Bool

    func makeNSView(context: Context) -> SpinningLabelView { SpinningLabelView() }

    func updateNSView(_ view: SpinningLabelView, context: Context) {
        view.artwork = artwork
        view.isSpinning = isSpinning
    }
}

private final class SpinningLabelView: NSView {
    private static let animationKey = "spin"
    private static let rotationKey = "transform.rotation.z"
    /// One turn at 33⅓ turns a minute.
    private static let secondsPerTurn: Double = 1.8

    private let disc = CALayer()
    private let note = CALayer()

    var artwork: NSImage? {
        didSet {
            guard artwork !== oldValue else { return }
            disc.contents = artwork
            note.isHidden = artwork != nil
        }
    }

    var isSpinning = false {
        didSet { if isSpinning != oldValue { updateSpin() } }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        disc.backgroundColor = CGColor(srgbRed: 0.72, green: 0.24, blue: 0.17, alpha: 1)
        disc.borderColor = CGColor(gray: 0, alpha: 0.35)
        disc.contentsGravity = .resizeAspectFill
        disc.masksToBounds = true
        note.contents = Self.noteImage
        note.contentsGravity = .resizeAspect
        disc.addSublayer(note)
        layer?.addSublayer(disc)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = bounds.width
        // Bounds and position, not frame, because the layer may be rotated.
        disc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        disc.cornerRadius = side / 2
        disc.borderWidth = side / 84
        note.frame = CGRect(x: side * 0.38, y: side * 0.64, width: side * 0.24, height: side * 0.24)
        CATransaction.commit()
    }

    private func updateSpin() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isSpinning {
            let start = disc.value(forKeyPath: Self.rotationKey) as? Double ?? 0
            let animation = CABasicAnimation(keyPath: Self.rotationKey)
            animation.fromValue = start
            animation.toValue = start - 2 * Double.pi
            animation.duration = Self.secondsPerTurn
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            disc.add(animation, forKey: Self.animationKey)
        } else {
            // Stop where it is instead of jumping back to the start.
            if let angle = disc.presentation()?.value(forKeyPath: Self.rotationKey) as? Double {
                disc.setValue(angle, forKeyPath: Self.rotationKey)
            }
            disc.removeAnimation(forKey: Self.animationKey)
        }
        CATransaction.commit()
    }

    private static var noteImage: NSImage? {
        let settings = NSImage.SymbolConfiguration(pointSize: 64, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.white.withAlphaComponent(0.85)]))
        return NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
            .withSymbolConfiguration(settings)
    }
}

/// The tonearm, drawn pointing straight down from its pivot and then swung to `angle`.
struct Tonearm: View {
    var angle: Angle
    var scale: CGFloat

    private static let counterweightLength: CGFloat = 26

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.16))
                .frame(width: 38 * scale, height: 38 * scale)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: scale))
                .position(Deck.scaled(Deck.pivot, by: scale))
            arm
                .rotationEffect(angle, anchor: pivotAnchor)
                .position(
                    x: Deck.pivot.x * scale,
                    y: (Deck.pivot.y + (Deck.armLength - Self.counterweightLength) / 2) * scale
                )
                .shadow(color: .black.opacity(0.45), radius: 3 * scale, x: 2 * scale, y: 4 * scale)
            Circle()
                .fill(LinearGradient(
                    colors: [Color(white: 0.95), Color(white: 0.55)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .frame(width: 18 * scale, height: 18 * scale)
                .position(Deck.scaled(Deck.pivot, by: scale))
        }
        .allowsHitTesting(false)
    }

    private var pivotAnchor: UnitPoint {
        UnitPoint(x: 0.5, y: Self.counterweightLength / (Deck.armLength + Self.counterweightLength))
    }

    private var arm: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(LinearGradient(
                    colors: [Color(white: 0.97), Color(white: 0.6)],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                .frame(width: 5 * scale, height: (Deck.armLength + Self.counterweightLength - 12) * scale)
            RoundedRectangle(cornerRadius: 3 * scale)
                .fill(Color(white: 0.2))
                .frame(width: 15 * scale, height: 18 * scale)
            RoundedRectangle(cornerRadius: 2.5 * scale)
                .fill(Color(white: 0.13))
                .frame(width: 12 * scale, height: 24 * scale)
                .offset(y: (Deck.armLength + Self.counterweightLength - 24) * scale)
        }
        .frame(width: 16 * scale, height: (Deck.armLength + Self.counterweightLength) * scale, alignment: .top)
    }
}
