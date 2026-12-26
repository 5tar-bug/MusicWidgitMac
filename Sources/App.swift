import AppKit
import ServiceManagement
import SwiftUI

@main
enum MusicWidgetApp {
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// Lets the first click on the widget press a button, even when another app is active.
private final class WidgetHostingView<Content: View>: NSHostingView<Content> {
    var contextMenu: NSMenu?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        if let contextMenu { NSMenu.popUpContextMenu(contextMenu, with: event, for: self) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let keepOnTopKey = "keepOnTop"
    private static let frameName = "MusicWidget"

    private let player = Player()
    private let style = WidgetStyle()
    private let menu = NSMenu()
    private lazy var fontMenu = FontMenu(style: style)
    private var panel: NSPanel?
    private var statusItem: NSStatusItem?
    private let keepOnTopItem = NSMenuItem(title: "Keep on Top", action: nil, keyEquivalent: "")
    private let backgroundItem = NSMenuItem(title: "Show Background", action: nil, keyEquivalent: "")
    private let sideItem = NSMenuItem(title: "Controls on the Side", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at Login", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.keepOnTopKey: false])
        makePanel()
        makeMenu()
        player.start()
    }

    private func makePanel() {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: WidgetLayout.defaultSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let hostingView = WidgetHostingView(rootView: WidgetView(player: player, style: style))
        hostingView.contextMenu = menu
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Don't set ignoresMouseEvents, even to false: that makes the see-through parts block clicks.
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        self.panel = panel

        // Return to the last size and position, unless that screen is gone or the widget is larger than it.
        panel.setFrameAutosaveName(Self.frameName)
        let restored = panel.setFrameUsingName(Self.frameName, force: true)
        let fits = NSScreen.screens.contains {
            $0.visibleFrame.intersects(panel.frame)
                && panel.frame.width <= $0.frame.width && panel.frame.height <= $0.frame.height
        }
        if !restored || !fits {
            panel.setContentSize(WidgetLayout.defaultSize)
            moveToCorner()
        }

        applyLevel()
        panel.orderFrontRegardless()
    }

    private func moveToCorner() {
        guard let panel, let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(
            x: area.maxX - panel.frame.width - 20,
            y: area.maxY - panel.frame.height - 20
        ))
    }

    private func applyLevel() {
        guard let panel else { return }
        if UserDefaults.standard.bool(forKey: Self.keepOnTopKey) {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            // Just above the desktop icons, behind every normal window.
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    private func makeMenu() {
        menu.delegate = self
        keepOnTopItem.action = #selector(toggleKeepOnTop)
        sideItem.action = #selector(toggleSide)
        loginItem.action = #selector(toggleLogin)
        backgroundItem.action = #selector(toggleBackground)
        let fontItem = NSMenuItem(title: "Font", action: nil, keyEquivalent: "")
        fontItem.submenu = fontMenu.menu
        let textColourItem = NSMenuItem(
            title: "Text Colour…", action: #selector(chooseTextColour), keyEquivalent: ""
        )
        let backgroundColourItem = NSMenuItem(
            title: "Background Colour…", action: #selector(chooseBackgroundColour), keyEquivalent: ""
        )
        let resetColoursItem = NSMenuItem(
            title: "Reset Colours", action: #selector(resetColours), keyEquivalent: ""
        )
        let resetFrameItem = NSMenuItem(
            title: "Reset Size and Position", action: #selector(resetFrame), keyEquivalent: ""
        )
        let groups = [
            [fontItem, textColourItem, backgroundItem, backgroundColourItem, resetColoursItem],
            [sideItem, resetFrameItem],
            [keepOnTopItem, loginItem]
        ]
        for (index, group) in groups.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            for item in group {
                if item.submenu == nil { item.target = self }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: "Quit Music Widget",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Music Widget")
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        keepOnTopItem.state = UserDefaults.standard.bool(forKey: Self.keepOnTopKey) ? .on : .off
        backgroundItem.state = style.showsBackground ? .on : .off
        sideItem.state = WidgetLayout.isSide(panel?.frame.size ?? .zero) ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleKeepOnTop() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: Self.keepOnTopKey), forKey: Self.keepOnTopKey)
        applyLevel()
        panel?.orderFrontRegardless()
    }

    @objc private func toggleSide() {
        guard let panel else { return }
        let size = WidgetLayout.switched(panel.frame.size)
        var frame = NSRect(
            x: panel.frame.minX, y: panel.frame.maxY - size.height, width: size.width, height: size.height
        )
        if let area = (panel.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = max(area.minX, min(frame.origin.x, area.maxX - frame.width))
            frame.origin.y = max(area.minY, min(frame.origin.y, area.maxY - frame.height))
        }
        panel.setFrame(frame, display: true)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    @objc private func chooseTextColour() { style.showPicker(for: .text) }
    @objc private func chooseBackgroundColour() { style.showPicker(for: .background) }
    @objc private func toggleBackground() { style.showsBackground.toggle() }
    @objc private func resetColours() { style.resetColours() }

    @objc private func resetFrame() {
        panel?.setContentSize(WidgetLayout.defaultSize)
        moveToCorner()
        panel?.orderFrontRegardless()
    }
}
