import AppKit
import SwiftUI

/// A class rather than `@State`: in newer SDKs `@State` is a macro that only full Xcode can expand,
/// and this project builds with just the command line tools.
private final class HoverState: ObservableObject {
    @Published var isHovering = false
    private var hideTask: DispatchWorkItem?

    /// Hides after a moment: the pointer leaves the widget while crossing a see-through gap to reach a grip.
    func setHovering(_ hovering: Bool) {
        hideTask?.cancel()
        hideTask = nil
        if hovering {
            isHovering = true
        } else {
            let task = DispatchWorkItem { [weak self] in self?.isHovering = false }
            hideTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: task)
        }
    }
}

/// Clicks pass through fully see-through parts of the window, so small controls get a barely visible backing.
private let clickableBacking = Color.black.opacity(0.06)

struct WidgetView: View {
    @ObservedObject var player: Player
    @ObservedObject var style: WidgetStyle
    @StateObject private var hover = HoverState()

    var body: some View {
        GeometryReader { geometry in
            WidgetContent(player: player, style: style, size: geometry.size)
        }
        .overlay(alignment: .leading) { handle(.leading) }
        .overlay(alignment: .trailing) { handle(.trailing) }
        .overlay(alignment: .topLeading) { handle(.topLeading) }
        .overlay(alignment: .topTrailing) { handle(.topTrailing) }
        .overlay(alignment: .bottomLeading) { handle(.bottomLeading) }
        .overlay(alignment: .bottomTrailing) { handle(.bottomTrailing) }
        .background(HoverTracker { [hover] in hover.setHovering($0) })
        .environment(\.colorScheme, .dark)
    }

    private func handle(_ position: ResizeHandle.Position) -> some View {
        ResizeHandle(position: position)
            .frame(width: position.isCorner ? 20 : 12, height: position.isCorner ? 20 : 64)
            .opacity(hover.isHovering ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: hover.isHovering)
            .accessibilityHidden(true)
    }
}

/// The turntable, text and controls, all drawn at the scale that fits `size`.
private struct WidgetContent: View {
    @ObservedObject var player: Player
    @ObservedObject var style: WidgetStyle
    var size: CGSize

    private var scale: CGFloat { WidgetLayout.scale(of: size) }

    var body: some View {
        let info = infoFrame
        ZStack(alignment: .topLeading) {
            if style.showsBackground {
                RoundedRectangle(cornerRadius: 22 * scale, style: .continuous)
                    .fill(Color(nsColor: style.background))
                    .allowsHitTesting(false)
            }
            turntable
            Group {
                if let track = player.track {
                    nowPlaying(track)
                } else {
                    idle
                }
            }
            .frame(width: info.width, height: info.height)
            // The background is optional, so shadows keep the text readable on any wallpaper.
            .shadow(color: style.outline.opacity(0.75), radius: 1 * scale, x: 0, y: 0.5 * scale)
            .shadow(color: style.outline.opacity(0.6), radius: 5 * scale, x: 0, y: 1 * scale)
            .offset(x: info.minX, y: info.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundColor(Color(nsColor: style.text))
    }

    /// Where the title and controls go: beside the record when there is room, otherwise under it.
    private var infoFrame: CGRect {
        let deckWidth = Deck.size.width * scale
        if WidgetLayout.isSide(size) {
            return CGRect(x: deckWidth, y: 66 * scale, width: size.width - deckWidth, height: 128 * scale)
        }
        return CGRect(x: 0, y: Deck.size.height * scale, width: deckWidth, height: 122 * scale)
    }

    private var turntable: some View {
        ZStack {
            RecordView(artwork: player.artwork, isSpinning: player.isPlaying, scale: scale)
                .position(Deck.scaled(Deck.center, by: scale))
            TimelineView(.periodic(from: Date(), by: 1)) { context in
                Tonearm(angle: Deck.armAngle(progress: armProgress(at: context.date)), scale: scale)
                    .animation(.easeInOut(duration: 0.8), value: player.isPlaying)
                    .animation(.easeInOut(duration: 0.8), value: player.track?.id)
            }
        }
        .frame(width: Deck.size.width * scale, height: Deck.size.height * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nil when paused, which returns the tonearm to its rest.
    private func armProgress(at date: Date) -> Double? {
        guard player.isPlaying, let track = player.track else { return nil }
        return track.duration > 0 ? player.position(at: date) / track.duration : 0
    }

    private func nowPlaying(_ track: Track) -> some View {
        VStack(spacing: 0) {
            Text(track.title)
                .font(style.font.font(size: 14 * scale, semibold: true))
                .lineLimit(1)
                // Fixed heights, so that fonts with tall lines don't push the controls out of place.
                .frame(height: 17 * scale)
            Text(track.artist.isEmpty ? track.album : track.artist)
                .font(style.font.font(size: 12 * scale))
                .opacity(0.88)
                .lineLimit(1)
                .frame(height: 15 * scale)
                .padding(.top, 2 * scale)
            Spacer(minLength: 4 * scale)
            progress(track)
            controls
        }
        .padding(.horizontal, 18 * scale)
        .padding(.top, 4 * scale)
        .padding(.bottom, 12 * scale)
    }

    private var controls: some View {
        HStack(spacing: 18 * scale) {
            ControlButton(symbol: "backward.fill", label: "Previous", size: 15, scale: scale) { player.previous() }
            ControlButton(
                symbol: player.isPlaying ? "pause.fill" : "play.fill",
                label: player.isPlaying ? "Pause" : "Play",
                size: 22,
                scale: scale
            ) { player.playPause() }
            ControlButton(symbol: "forward.fill", label: "Next", size: 15, scale: scale) { player.next() }
        }
        .frame(maxWidth: .infinity)
    }

    private func progress(_ track: Track) -> some View {
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            let position = player.position(at: context.date)
            VStack(spacing: scale) {
                SeekBar(value: track.duration > 0 ? position / track.duration : 0, color: style.text) { fraction in
                    if track.duration > 0 { player.seek(to: fraction * track.duration) }
                }
                .frame(height: 12 * scale)
                .background(RoundedRectangle(cornerRadius: 6 * scale).fill(clickableBacking))
                HStack {
                    Text(Self.time(position))
                    Spacer()
                    if track.duration > 0 { Text(Self.time(track.duration)) }
                }
                .font(style.font.font(size: 10 * scale).monospacedDigit())
                .opacity(0.88)
                .lineLimit(1)
                .frame(height: 13 * scale)
            }
        }
    }

    private var idle: some View {
        VStack(spacing: 10 * scale) {
            if let app = player.blockedApp {
                Text("Allow control of \(app.name)")
                    .font(style.font.font(size: 14 * scale, semibold: true))
                Text("Turn on \(app.name) for Music Widget in Privacy & Security > Automation.")
                    .font(style.font.font(size: 11 * scale))
                    .opacity(0.88)
                    .multilineTextAlignment(.center)
                PillButton(
                    title: "Open Settings", scale: scale, fill: style.outline, font: style.font,
                    action: openAutomationSettings
                )
            } else {
                Text("Nothing playing")
                    .font(style.font.font(size: 14 * scale, semibold: true))
                HStack(spacing: 8 * scale) {
                    ForEach(installedApps, id: \.self) { app in
                        PillButton(
                            title: "Open \(app.name)", scale: scale, fill: style.outline, font: style.font
                        ) { player.open(app) }
                    }
                }
            }
        }
        .padding(.horizontal, 16 * scale)
    }

    private var installedApps: [MusicApp] {
        MusicApp.allCases.filter {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.rawValue) != nil
        }
    }

    private func openAutomationSettings() {
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    private static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct ControlButton: View {
    var symbol: String
    var label: String
    var size: CGFloat
    var scale: CGFloat
    var action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * scale))
                .frame(width: 32 * scale, height: 28 * scale)
                .background(RoundedRectangle(cornerRadius: 6 * scale).fill(clickableBacking))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(hover.isHovering ? 1 : 0.85)
        .onHover { hover.isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct PillButton: View {
    var title: String
    var scale: CGFloat
    var fill: Color
    var font: WidgetFont
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(font.font(size: 12 * scale))
                .padding(.horizontal, 12 * scale)
                .padding(.vertical, 5 * scale)
                .background(Capsule().fill(fill.opacity(0.5)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// An AppKit view, because a SwiftUI drag here would move the whole widget instead.
private struct SeekBar: NSViewRepresentable {
    var value: Double
    var color: NSColor
    var onSeek: (Double) -> Void

    func makeNSView(context: Context) -> SeekBarView { SeekBarView() }

    func updateNSView(_ view: SeekBarView, context: Context) {
        view.value = value
        view.color = color
        view.onSeek = onSeek
    }
}

private final class SeekBarView: NSView {
    var value: Double = 0 { didSet { needsDisplay = true } }
    var color: NSColor = .white { didSet { needsDisplay = true } }
    var onSeek: ((Double) -> Void)?
    private var dragValue: Double? { didSet { needsDisplay = true } }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let fraction = CGFloat(min(max(dragValue ?? value, 0), 1))
        let height = bounds.height / (dragValue == nil ? 3 : 2)
        var bar = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
        // Dark under light gives a grey that shows on both light and dark wallpapers.
        let track = NSBezierPath(roundedRect: bar, xRadius: height / 2, yRadius: height / 2)
        NSColor.black.withAlphaComponent(0.45).setFill()
        track.fill()
        NSColor.white.withAlphaComponent(0.25).setFill()
        track.fill()
        bar.size.width = max(height, bounds.width * fraction)
        color.setFill()
        NSBezierPath(roundedRect: bar, xRadius: height / 2, yRadius: height / 2).fill()
    }

    override func mouseDown(with event: NSEvent) { dragValue = fraction(at: event) }
    override func mouseDragged(with event: NSEvent) { dragValue = fraction(at: event) }

    override func mouseUp(with event: NSEvent) {
        let target = fraction(at: event)
        value = target
        dragValue = nil
        onSeek?(target)
    }

    private func fraction(at event: NSEvent) -> Double {
        guard bounds.width > 0 else { return 0 }
        let x = convert(event.locationInWindow, from: nil).x
        return Double(min(max(x / bounds.width, 0), 1))
    }
}
