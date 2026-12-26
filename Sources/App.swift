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
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let keepOnTopKey = "keepOnTop"
    private static let frameName = "MusicWidget"

    private let player = Player()
    private var panel: NSPanel?
    private var statusItem: NSStatusItem?
    private let keepOnTopItem = NSMenuItem(title: "Keep on Top", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at Login", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.keepOnTopKey: true])
        makePanel()
        makeMenu()
        player.start()
    }

    private func makePanel() {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: WidgetView.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = WidgetHostingView(rootView: WidgetView(player: player))
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        self.panel = panel

        // Return to the last position, unless that screen is no longer connected.
        let restored = panel.setFrameUsingName(Self.frameName)
        panel.setContentSize(WidgetView.size)
        let isVisible = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
        if !restored || !isVisible { moveToCorner() }
        panel.setFrameAutosaveName(Self.frameName)

        applyLevel()
        panel.orderFrontRegardless()
    }

    private func moveToCorner() {
        guard let panel, let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(
            x: area.maxX - WidgetView.size.width - 20,
            y: area.maxY - WidgetView.size.height - 20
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
        let menu = NSMenu()
        menu.delegate = self
        keepOnTopItem.action = #selector(toggleKeepOnTop)
        loginItem.action = #selector(toggleLogin)
        let reset = NSMenuItem(title: "Reset Position", action: #selector(resetPosition), keyEquivalent: "")
        for item in [keepOnTopItem, loginItem, reset] {
            item.target = self
            menu.addItem(item)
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
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleKeepOnTop() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: Self.keepOnTopKey), forKey: Self.keepOnTopKey)
        applyLevel()
        panel?.orderFrontRegardless()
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

    @objc private func resetPosition() {
        moveToCorner()
        panel?.orderFrontRegardless()
    }
}
