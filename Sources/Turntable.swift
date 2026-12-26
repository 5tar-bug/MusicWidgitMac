import AppKit
import SwiftUI

/// Sizes and positions of the turntable's parts, in points from the widget's top left corner.
enum Deck {
    static let center = CGPoint(x: 126, y: 130)
    static let platterRadius: CGFloat = 114
    static let recordRadius: CGFloat = 108
    static let labelRadius: CGFloat = 42
    static let pivot = CGPoint(x: 248, y: 38)
    static let armLength: CGFloat = 140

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

/// The walnut base.
struct Plinth: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.43, green: 0.26, blue: 0.16),
                    Color(red: 0.31, green: 0.18, blue: 0.11),
                    Color(red: 0.22, green: 0.12, blue: 0.07)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { context, size in
                // Wood grain: gently waving lines of uneven strength.
                for line in 0..<62 {
                    let index = Double(line)
                    let baseY = index * 6 + 2 * sin(index * 2.3)
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: baseY))
                    for x in stride(from: 10.0, through: Double(size.width), by: 10) {
                        let wave = 3 * sin(x / 58 + index * 0.21) + 1.2 * sin(x / 23 + index * 0.5)
                        path.addLine(to: CGPoint(x: x, y: baseY + wave))
                    }
                    let strength = 0.07 + 0.06 * sin(index * 1.7)
                    context.stroke(path, with: .color(.black.opacity(strength)), lineWidth: 1.4)
                }
            }
        }
    }
}

/// The platter with a record on it. The record turns while `isSpinning`; the light on it stays still.
struct RecordView: View {
    var artwork: NSImage?
    var isSpinning: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var baseAngle: Double = 0
    @State private var spinStart: Date?

    /// 33⅓ turns a minute.
    private static let degreesPerSecond: Double = 200

    private var shouldSpin: Bool { isSpinning && !reduceMotion }

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(
                    colors: [Color(white: 0.78), Color(white: 0.36)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .frame(width: Deck.platterRadius * 2, height: Deck.platterRadius * 2)
                .shadow(color: .black.opacity(0.5), radius: 7, x: 0, y: 4)
            vinyl
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !shouldSpin)) { context in
                label.rotationEffect(.degrees(angle(at: context.date)))
            }
            Circle()
                .fill(Color(white: 0.85))
                .frame(width: 7, height: 7)
                .shadow(color: .black.opacity(0.6), radius: 1, x: 0, y: 1)
        }
        .onAppear { spinStart = shouldSpin ? Date() : nil }
        .onChange(of: shouldSpin) { spinning in
            let now = Date()
            baseAngle = angle(at: now)
            spinStart = spinning ? now : nil
        }
    }

    private func angle(at date: Date) -> Double {
        guard let spinStart else { return baseAngle }
        let turned = max(0, date.timeIntervalSince(spinStart)) * Self.degreesPerSecond
        return (baseAngle + turned).truncatingRemainder(dividingBy: 360)
    }

    private var vinyl: some View {
        ZStack {
            Circle().fill(Color(white: 0.06))
            Canvas { context, size in
                let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                for radius in stride(from: Deck.labelRadius + 6, to: Deck.recordRadius - 3, by: 2.5) {
                    let circle = CGRect(
                        x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2
                    )
                    context.stroke(Path(ellipseIn: circle), with: .color(.white.opacity(0.07)), lineWidth: 0.7)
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
        .frame(width: Deck.recordRadius * 2, height: Deck.recordRadius * 2)
    }

    private var label: some View {
        ZStack {
            Color(red: 0.72, green: 0.24, blue: 0.17)
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .offset(y: -21)
            }
        }
        .frame(width: Deck.labelRadius * 2, height: Deck.labelRadius * 2)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
    }
}

/// The tonearm, drawn pointing straight down from its pivot and then swung to `angle`.
struct Tonearm: View {
    var angle: Angle

    private static let counterweightLength: CGFloat = 26

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.16))
                .frame(width: 38, height: 38)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .position(Deck.pivot)
            arm
                .rotationEffect(angle, anchor: pivotAnchor)
                .position(x: Deck.pivot.x, y: Deck.pivot.y + (Deck.armLength - Self.counterweightLength) / 2)
                .shadow(color: .black.opacity(0.45), radius: 3, x: 2, y: 4)
            Circle()
                .fill(LinearGradient(
                    colors: [Color(white: 0.95), Color(white: 0.55)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .frame(width: 18, height: 18)
                .position(Deck.pivot)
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
                .frame(width: 5, height: Deck.armLength + Self.counterweightLength - 12)
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(white: 0.2))
                .frame(width: 15, height: 18)
            RoundedRectangle(cornerRadius: 2.5)
                .fill(Color(white: 0.13))
                .frame(width: 12, height: 24)
                .offset(y: Deck.armLength + Self.counterweightLength - 24)
        }
        .frame(width: 16, height: Deck.armLength + Self.counterweightLength, alignment: .top)
    }
}
