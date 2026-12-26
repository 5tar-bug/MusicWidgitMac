import AppKit
import SwiftUI

/// The colours and font chosen in the menu. The text colour is also used for the buttons and progress bar.
@MainActor
final class WidgetStyle: NSObject, ObservableObject {
    enum Part: String {
        case text = "textColour"
        case background = "backgroundColour"

        var defaultColor: NSColor {
            switch self {
            case .text: return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            case .background: return NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 0.85)
            }
        }
    }

    private static let showsBackgroundKey = "showsBackground"
    private static let fontKey = "font"

    @Published private(set) var text: NSColor
    @Published private(set) var background: NSColor
    @Published var showsBackground: Bool {
        didSet { UserDefaults.standard.set(showsBackground, forKey: Self.showsBackgroundKey) }
    }

    @Published var font: WidgetFont {
        didSet { UserDefaults.standard.set(font.name, forKey: Self.fontKey) }
    }

    /// The part the shared colour panel is changing at the moment.
    private var editedPart: Part?

    override init() {
        text = WidgetStyle.saved(.text)
        background = WidgetStyle.saved(.background)
        showsBackground = UserDefaults.standard.bool(forKey: WidgetStyle.showsBackgroundKey)
        font = WidgetFont(
            name: UserDefaults.standard.string(forKey: WidgetStyle.fontKey) ?? WidgetFont.SystemStyle.standard.rawValue
        )
        super.init()
    }

    /// Contrasts with the text: dark behind light colours, light behind dark ones.
    var outline: Color {
        let luminance = 0.2126 * text.redComponent + 0.7152 * text.greenComponent + 0.0722 * text.blueComponent
        return luminance < 0.4 ? .white : .black
    }

    func showPicker(for part: Part) {
        if part == .background { showsBackground = true }
        editedPart = part
        let picker = NSColorPanel.shared
        picker.title = part == .text ? "Text Colour" : "Background Colour"
        picker.isContinuous = true
        // The background can be see-through; the text is always solid.
        picker.showsAlpha = part == .background
        load(part, into: picker)
        NSApp.activate(ignoringOtherApps: true)
        picker.makeKeyAndOrderFront(nil)
    }

    func resetColours() {
        for part in [Part.text, .background] {
            set(part.defaultColor, for: part)
            UserDefaults.standard.removeObject(forKey: part.rawValue)
        }
        if let editedPart { load(editedPart, into: NSColorPanel.shared) }
    }

    /// Disconnects the panel while its colour is set, so that this doesn't count as the user picking one.
    private func load(_ part: Part, into picker: NSColorPanel) {
        picker.setTarget(nil)
        picker.setAction(nil)
        picker.color = part == .text ? text : background
        picker.setTarget(self)
        picker.setAction(#selector(pickerChanged(_:)))
    }

    @objc private func pickerChanged(_ sender: NSColorPanel) {
        // Pattern colours have no RGB value, so they are ignored.
        guard let part = editedPart, let picked = sender.color.usingColorSpace(.sRGB) else { return }
        let color = part == .text ? picked.withAlphaComponent(1) : picked
        set(color, for: part)
        let components = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
        UserDefaults.standard.set(components.map { Double($0) }, forKey: part.rawValue)
    }

    private func set(_ color: NSColor, for part: Part) {
        switch part {
        case .text: text = color
        case .background: background = color
        }
    }

    private static func saved(_ part: Part) -> NSColor {
        guard let parts = UserDefaults.standard.array(forKey: part.rawValue) as? [Double], parts.count == 4 else {
            return part.defaultColor
        }
        return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: parts[3])
    }
}
