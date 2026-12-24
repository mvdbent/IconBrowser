import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut that works while another app is active.
///
/// Uses Carbon's `RegisterEventHotKey`, which is still the supported way to register a global
/// hot key: it works in the App Sandbox and, unlike monitoring all key events, needs no
/// Accessibility permission. The shortcut is released when the object is deallocated.
@MainActor
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    /// - Parameters:
    ///   - keyCode: A virtual key code, e.g. `kVK_ANSI_L`.
    ///   - modifiers: Carbon modifier flags, e.g. `cmdKey | optionKey | shiftKey`.
    /// Returns `nil` when the shortcut can't be registered (for example because another app owns it).
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        // The handler is a C function pointer, so it can't capture anything; `self` travels in userData.
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            // Hot key events are delivered on the main thread via the application event target.
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &eventType, context, &handlerRef)
        guard installStatus == noErr else { return nil }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4943_4252), id: 1) // "ICBR"
        let registerStatus = RegisterEventHotKey(
            UInt32(keyCode),
            UInt32(modifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard registerStatus == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            return nil
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
