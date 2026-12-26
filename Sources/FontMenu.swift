import AppKit
import SwiftUI

/// The font of the widget's text: one of Apple's system styles, or a font family installed on this Mac.
enum WidgetFont: Equatable {
    case system(SystemStyle)
    case family(String)

    enum SystemStyle: String, CaseIterable {
        case standard = "System"
        case rounded = "System Rounded"
        case serif = "System Serif"
        case monospaced = "System Monospaced"

        var design: NSFontDescriptor.SystemDesign {
            switch self {
            case .standard: return .default
            case .rounded: return .rounded
            case .serif: return .serif
            case .monospaced: return .monospaced
            }
        }
    }

    /// The name shown in the menu and saved between launches.
    var name: String {
        switch self {
        case .system(let style): return style.rawValue
        case .family(let family): return family
        }
    }

    init(name: String) {
        if let style = SystemStyle(rawValue: name) {
            self = .system(style)
        } else {
            self = .family(name)
        }
    }

    @MainActor func font(size: CGFloat, semibold: Bool = false) -> Font {
        Font(nsFont(size: size, semibold: semibold) as CTFont)
    }

    @MainActor func nsFont(size: CGFloat, semibold: Bool = false) -> NSFont {
        let standard = NSFont.systemFont(ofSize: size, weight: semibold ? .semibold : .regular)
        switch self {
        case .system(let style):
            guard let descriptor = standard.fontDescriptor.withDesign(style.design) else { return standard }
            return NSFont(descriptor: descriptor, size: size) ?? standard
        case .family(let family):
            // The font may have been removed since it was chosen.
            guard let face = Self.face(of: family, semibold: semibold) else { return standard }
            return NSFont(name: face, size: size) ?? standard
        }
    }

    /// The family's upright, normal-width face that is closest to the weight wanted.
    @MainActor private static func face(of family: String, semibold: Bool) -> String? {
        // On NSFontManager's scale, 5 is regular and 8 is semibold.
        let wantedWeight = semibold ? 8 : 5
        let unwanted: NSFontTraitMask = [
            .italicFontMask, .condensedFontMask, .narrowFontMask, .compressedFontMask, .expandedFontMask
        ]
        var best: (name: String, penalty: Int)?
        // Each member is: PostScript name, face name, weight, traits.
        for member in NSFontManager.shared.availableMembers(ofFontFamily: family) ?? [] {
            guard member.count >= 4, let name = member[0] as? String,
                  let weight = (member[2] as? NSNumber)?.intValue,
                  let traits = (member[3] as? NSNumber)?.uintValue else { continue }
            let isPlain = NSFontTraitMask(rawValue: traits).isDisjoint(with: unwanted)
            let penalty = abs(weight - wantedWeight) + (isPlain ? 0 : 100)
            if penalty < best?.penalty ?? Int.max { best = (name, penalty) }
        }
        return best?.name
    }
}

/// The Font submenu, with each name written in its own font.
@MainActor
final class FontMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: "Font")
    private let style: WidgetStyle
    private var listedFamilies: [String]?

    init(style: WidgetStyle) {
        self.style = style
        super.init()
        menu.delegate = self
    }

    /// Filled when first opened, because loading every font takes a moment.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let families = NSFontManager.shared.availableFontFamilies
        if families != listedFamilies {
            listedFamilies = families
            fill(with: families)
        }
        for item in menu.items {
            item.state = item.representedObject as? String == style.font.name ? .on : .off
        }
    }

    /// Without this, macOS would fill the menu just to look for keyboard shortcuts in it.
    func menuHasKeyEquivalent(
        _ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool { false }

    private func fill(with families: [String]) {
        menu.removeAllItems()
        for style in WidgetFont.SystemStyle.allCases {
            let font = WidgetFont.system(style)
            add(font, title: font.name, shownIn: font.nsFont(size: 14))
        }
        menu.addItem(.separator())
        let letters = CharacterSet(charactersIn: "AZaz09")
        for family in families where !family.hasPrefix(".") {
            let font = WidgetFont.family(family)
            let sample = font.nsFont(size: 14)
            // Leaves out symbol fonts and ones without Latin letters, which couldn't show most titles.
            guard sample.coveredCharacterSet.isSuperset(of: letters) else { continue }
            add(font, title: NSFontManager.shared.localizedName(forFamily: family, face: nil), shownIn: sample)
        }
    }

    private func add(_ font: WidgetFont, title: String, shownIn sample: NSFont) {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title, attributes: [.font: sample])
        item.representedObject = font.name
        item.target = self
        menu.addItem(item)
    }

    @objc private func choose(_ item: NSMenuItem) {
        if let name = item.representedObject as? String { style.font = WidgetFont(name: name) }
    }
}
