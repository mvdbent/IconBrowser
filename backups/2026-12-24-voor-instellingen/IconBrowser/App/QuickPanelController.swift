import AppKit
import SwiftUI
import Carbon.HIToolbox

/// A floating panel that can take keyboard input without activating the app, like Spotlight:
/// you type in it while your word processor stays the frontmost app.
private final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// Esc closes the panel (also when the search field doesn't handle it).
    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

/// Owns the menu bar icon, the global shortcut (⌥⇧⌘L) and the quick search panel they both open.
@MainActor
final class QuickPanelController: NSObject, NSWindowDelegate {
    private let catalog: IconCatalog
    private let panelState = QuickPanelState()
    private let statusItem: NSStatusItem
    private lazy var panel: QuickPanel = makePanel()
    private var hotKey: GlobalHotKey?

    init(catalog: IconCatalog) {
        self.catalog = catalog
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "square.grid.3x3.square", accessibilityDescription: "IconBrowser")
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(statusItemClicked)
            button.toolTip = String(localized: "Search logos (⌥⇧⌘L)", comment: "Tooltip of the menu bar icon that opens the quick search panel.")
        }

        hotKey = GlobalHotKey(keyCode: kVK_ANSI_L, modifiers: cmdKey | optionKey | shiftKey) { [weak self] in
            self?.toggle(anchoredToStatusItem: false)
        }
    }

    @objc private func statusItemClicked() {
        toggle(anchoredToStatusItem: true)
    }

    private func toggle(anchoredToStatusItem: Bool) {
        if panel.isVisible {
            close()
        } else {
            show(anchoredToStatusItem: anchoredToStatusItem)
        }
    }

    private func show(anchoredToStatusItem: Bool) {
        position(anchoredToStatusItem: anchoredToStatusItem)
        panelState.openCount += 1
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        panel.orderOut(nil)
    }

    /// Below the menu bar icon when opened from there; otherwise centred near the top of the
    /// screen with the mouse pointer, where Spotlight appears.
    private func position(anchoredToStatusItem: Bool) {
        let size = panel.frame.size
        if anchoredToStatusItem,
           let button = statusItem.button,
           let buttonWindow = button.window {
            let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            let visible = buttonWindow.screen?.visibleFrame ?? buttonFrame
            var x = buttonFrame.midX - size.width / 2
            x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
            panel.setFrameOrigin(NSPoint(x: x, y: buttonFrame.minY - size.height - 6))
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let x = visible.midX - size.width / 2
        let y = visible.minY + visible.height * 0.75 - size.height / 2
        panel.setFrameOrigin(NSPoint(x: x, y: min(y, visible.maxY - size.height - 8)))
    }

    private func makePanel() -> QuickPanel {
        let panel = QuickPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 460),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        // Show on the current Space, also over full-screen apps.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let rootView = QuickSearchView(
            catalog: catalog,
            panelState: panelState,
            onClose: { [weak self] in self?.close() },
            onOpenMainWindow: { [weak self] in self?.openMainWindow() }
        )
        panel.contentViewController = NSHostingController(rootView: rootView)
        panel.setContentSize(NSSize(width: 440, height: 460))
        return panel
    }

    /// Clicking anywhere else closes the panel, like a menu.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// Brings an existing main window forward, or opens a new one when all windows are closed.
    private func openMainWindow() {
        close()
        NSApp.activate()
        let mainWindows = NSApp.windows.filter { !($0 is NSPanel) && $0.canBecomeMain }
        if let window = mainWindows.first {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            // Re-opening the running app sends a "reopen" event; SwiftUI answers it by
            // creating a new WindowGroup window, just like clicking the Dock icon.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
