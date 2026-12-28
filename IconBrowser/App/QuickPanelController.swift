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
    private let router: MainWindowRouter
    private let onOpenSettings: () -> Void
    private let onCheckForUpdates: () -> Void
    private let panelState = QuickPanelState()
    private let statusItem: NSStatusItem
    private lazy var panel: QuickPanel = makePanel()
    private var hotKey: GlobalHotKey?

    init(
        catalog: IconCatalog,
        router: MainWindowRouter,
        onOpenSettings: @escaping () -> Void,
        onCheckForUpdates: @escaping () -> Void
    ) {
        self.catalog = catalog
        self.router = router
        self.onOpenSettings = onOpenSettings
        self.onCheckForUpdates = onCheckForUpdates
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "square.grid.3x3.square", accessibilityDescription: "Icon Browser")
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(statusItemClicked)
            // Left click opens the panel; right click (or Control-click) shows a menu.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = String(localized: "Search logos (⌥⇧⌘L)", comment: "Tooltip of the menu bar icon that opens the quick search panel.")
        }

        hotKey = GlobalHotKey(keyCode: kVK_ANSI_L, modifiers: cmdKey | optionKey | shiftKey) { [weak self] in
            self?.toggle(anchoredToStatusItem: false)
        }
    }

    /// "Show in Menu Bar" setting. The shortcut keeps working either way.
    func setStatusItemVisible(_ visible: Bool) {
        statusItem.isVisible = visible
        if !visible {
            if isAttached { setAttached(false) }
            if panel.isVisible { close() }
        }
    }

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showStatusMenu()
        } else {
            toggle(anchoredToStatusItem: true)
        }
    }

    /// Right-click menu of the menu bar icon: the app's main actions, including Quit, which is
    /// otherwise hard to reach when the app isn't in the Dock.
    private func showStatusMenu() {
        let menu = NSMenu()
        let openItem = NSMenuItem(
            title: String(localized: "Open Icon Browser", comment: "Button in the quick search panel that opens the main window."),
            action: #selector(openMainWindowFromMenu), keyEquivalent: ""
        )
        let settingsItem = NSMenuItem(
            title: String(localized: "Settings…", comment: "Button in the quick search panel and app menu item that opens the Settings window."),
            action: #selector(openSettingsFromMenu), keyEquivalent: ","
        )
        let updatesItem = NSMenuItem(
            title: String(localized: "Check for Updates…", comment: "App menu, menu bar icon menu and Settings button that checks GitHub for a newer version."),
            action: #selector(checkForUpdatesFromMenu), keyEquivalent: ""
        )
        let quitItem = NSMenuItem(
            title: String(localized: "Quit Icon Browser", comment: "Menu bar icon menu item that quits the app."),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
        openItem.target = self
        settingsItem.target = self
        updatesItem.target = self
        quitItem.target = NSApp
        menu.items = [openItem, settingsItem, updatesItem, .separator(), quitItem]

        // Temporarily attach the menu so it opens in the standard spot under the icon,
        // then detach it again so a left click keeps opening the panel.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// From the menu bar icon's menu: there's no search to carry over, so this goes to Home.
    @objc private func openMainWindowFromMenu() {
        openMainWindow(query: "")
    }

    @objc private func openSettingsFromMenu() {
        close()
        onOpenSettings()
    }

    @objc private func checkForUpdatesFromMenu() {
        close()
        onCheckForUpdates()
    }

    /// The panel stays open when you switch apps, so a click or the shortcut first brings it
    /// forward if it's behind your focus; only when it already has focus does it close.
    private func toggle(anchoredToStatusItem: Bool) {
        if panel.isVisible && panel.isKeyWindow {
            close()
        } else if panel.isVisible {
            panelState.openCount += 1
            panel.makeKeyAndOrderFront(nil)
        } else {
            show(anchoredToStatusItem: anchoredToStatusItem)
        }
    }

    private func show(anchoredToStatusItem: Bool) {
        if anchoredToStatusItem, let frame = attachedFrame() {
            move(to: frame, attached: true)
        } else if !isAttached {
            // Opened with the shortcut: centred near the top of the screen with the pointer,
            // where Spotlight appears. A panel that's still attached stays under the icon.
            move(to: centeredFrame(), attached: false)
        } else if let frame = attachedFrame() {
            move(to: frame, attached: true)
        }
        panelState.openCount += 1
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        panel.orderOut(nil)
    }

    // MARK: - Attached to the menu bar icon

    /// Whether the panel hangs in its spot under the menu bar icon.
    private var isAttached = false
    /// Set while the app moves the panel itself, so those moves don't count as dragging it away.
    private var isRepositioning = false
    private var dragEndCheck: DispatchWorkItem?

    /// How close to its spot under the icon a dragged panel must be dropped to snap back.
    private let snapDistance = CGSize(width: 160, height: 40)

    private var statusButtonFrame: NSRect? {
        guard statusItem.isVisible,
              let button = statusItem.button,
              let buttonWindow = button.window else { return nil }
        return buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// The panel's frame when hanging just below the menu bar icon, kept on screen.
    /// `nil` when the menu bar icon is hidden.
    private func attachedFrame() -> NSRect? {
        guard let buttonFrame = statusButtonFrame else { return nil }
        let size = QuickPanelMetrics.windowSize
        let screen = statusItem.button?.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? buttonFrame
        var x = buttonFrame.midX - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        return NSRect(x: x, y: buttonFrame.minY - size.height - 6, width: size.width, height: size.height)
    }

    private func centeredFrame() -> NSRect {
        let size = QuickPanelMetrics.windowSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        let x = visible.midX - size.width / 2
        let y = min(visible.minY + visible.height * 0.75 - size.height / 2, visible.maxY - size.height - 8)
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Moves the panel without treating it as a user drag.
    private func move(to frame: NSRect, attached: Bool, animated: Bool = false) {
        isRepositioning = true
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            } completionHandler: { [weak self] in
                Task { @MainActor in self?.isRepositioning = false }
            }
        } else {
            panel.setFrame(frame, display: true)
            isRepositioning = false
        }
        setAttached(attached)
    }

    private func setAttached(_ attached: Bool) {
        isAttached = attached
    }

    /// Dragging the panel away detaches it; when you let go near its spot under the icon,
    /// it snaps back into place there.
    func windowDidMove(_ notification: Notification) {
        guard !isRepositioning else { return }
        if isAttached { setAttached(false) }

        dragEndCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in self?.checkDragEnded() }
        dragEndCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: check)
    }

    private func checkDragEnded() {
        // Still holding the mouse button: the drag isn't over yet.
        guard NSEvent.pressedMouseButtons == 0 else {
            windowDidMove(Notification(name: NSWindow.didMoveNotification))
            return
        }
        guard !isAttached, let target = attachedFrame() else { return }
        let frame = panel.frame
        if abs(frame.maxY - target.maxY) < snapDistance.height,
           abs(frame.midX - target.midX) < snapDistance.width {
            move(to: target, attached: true, animated: true)
        }
    }

    private func makePanel() -> QuickPanel {
        let panel = QuickPanel(
            contentRect: NSRect(origin: .zero, size: QuickPanelMetrics.windowSize),
            // Borderless: a (hidden) title bar still takes room and made the window shorter than
            // its content, cutting off the footer. Dragging is done by `WindowDragArea` instead.
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )
        // The window itself draws nothing; the SwiftUI content provides a glass background
        // (see `QuickPanelBackground`) and the shadow follows its rounded shape.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        // Dragging is handled by `WindowDragArea` in the SwiftUI content: the hosting view
        // doesn't pass background clicks on to the window, so this alone isn't enough.
        panel.isMovableByWindowBackground = true
        // Borderless panels don't get the usual window animation; keep the standard fade.
        panel.animationBehavior = .utilityWindow
        panel.isReleasedWhenClosed = false
        // Show on the current Space, also over full-screen apps.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let rootView = QuickSearchView(
            catalog: catalog,
            panelState: panelState,
            onClose: { [weak self] in self?.close() },
            onOpenMainWindow: { [weak self] query in self?.openMainWindow(query: query) },
            onOpenSettings: { [weak self] in
                self?.close()
                self?.onOpenSettings()
            }
        )
        let controller = NSHostingController(rootView: rootView)
        // The window has a fixed size; don't let SwiftUI resize it on its own.
        controller.sizingOptions = []
        panel.contentViewController = controller
        panel.setContentSize(QuickPanelMetrics.windowSize)
        return panel
    }

    /// Brings an existing main window forward, or opens a new one when all windows are closed,
    /// showing the panel's search there (or Home when `query` is empty).
    private func openMainWindow(query: String) {
        close()
        router.open(query: query)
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
