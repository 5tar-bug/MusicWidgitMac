import AppKit
import SwiftUI

/// The chosen colour for the text, buttons and progress bar.
@MainActor
final class TextStyle: NSObject, ObservableObject {
    private static let key = "textColour"

    @Published private(set) var nsColor: NSColor = .white

    var color: Color { Color(nsColor: nsColor) }

    /// Contrasts with the text: dark behind light colours, light behind dark ones.
    var outline: Color { isDark ? .white : .black }

    private var isDark: Bool {
        let luminance = 0.2126 * nsColor.redComponent + 0.7152 * nsColor.greenComponent
            + 0.0722 * nsColor.blueComponent
        return luminance < 0.4
    }

    override init() {
        super.init()
        if let parts = UserDefaults.standard.array(forKey: Self.key) as? [Double], parts.count == 3 {
            nsColor = NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
        } else {
            nsColor = Self.defaultColor
        }
    }

    private static var defaultColor: NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) }

    func showPicker() {
        let picker = NSColorPanel.shared
        picker.showsAlpha = false
        picker.isContinuous = true
        picker.color = nsColor
        picker.setTarget(self)
        picker.setAction(#selector(pickerChanged(_:)))
        NSApp.activate(ignoringOtherApps: true)
        picker.makeKeyAndOrderFront(nil)
    }

    func reset() {
        nsColor = Self.defaultColor
        UserDefaults.standard.removeObject(forKey: Self.key)
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.color = nsColor }
    }

    @objc private func pickerChanged(_ sender: NSColorPanel) {
        // Pattern colours have no RGB value, so they are ignored.
        guard let color = sender.color.usingColorSpace(.sRGB) else { return }
        nsColor = color.withAlphaComponent(1)
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { Double($0) }
        UserDefaults.standard.set(parts, forKey: Self.key)
    }
}
