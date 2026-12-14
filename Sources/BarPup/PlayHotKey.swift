import Carbon
import Foundation

/// One application-wide shortcut. The app delegate owns this object. Carbon
/// never receives a raw pointer to a Swift instance that could be released.
@MainActor
final class PlayHotKey {
    private static weak var active: PlayHotKey?
    private static let code = UInt32(kVK_ANSI_B)
    private static let modifiers = UInt32(controlKey | shiftKey)
    private static let identifier = EventHotKeyID(signature: 0x42505550, id: 1) // BPUP

    private let action: @MainActor () -> Void
    private var unregister: (@MainActor () -> Void)?
    private var press = Press()

    struct Press {
        private var held = false

        mutating func shouldFire(_ kind: UInt32) -> Bool {
            if kind == UInt32(kEventHotKeyReleased) { held = false }
            guard kind == UInt32(kEventHotKeyPressed), !held else { return false }
            held = true
            return true
        }
    }

    static func conflicts(with shortcuts: [[String: Any]]) -> Bool {
        shortcuts.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true &&
            $0[kHISymbolicHotKeyCode as String] as? UInt32 == code &&
            $0[kHISymbolicHotKeyModifiers as String] as? UInt32 == modifiers
        }
    }

    init?(action: @escaping @MainActor () -> Void) {
        self.action = action
        var result: Unmanaged<CFArray>?
        guard Self.active == nil, let target = GetApplicationEventTarget(),
              CopySymbolicHotKeys(&result) == noErr,
              let shortcuts = result?.takeRetainedValue() as? [[String: Any]],
              !Self.conflicts(with: shortcuts) else { return nil }

        var key: EventHotKeyRef?
        guard RegisterEventHotKey(Self.code, Self.modifiers, Self.identifier, target,
                                  UInt32(kEventHotKeyExclusive), &key) == noErr,
              let key else { return nil }

        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        var handler: EventHandlerRef?
        let status = InstallEventHandler(target, { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                PlayHotKey.active?.handle(event) ?? OSStatus(eventNotHandledErr)
            }
        }, events.count, events, nil, &handler)
        guard status == noErr, let handler else {
            UnregisterEventHotKey(key)
            return nil
        }
        unregister = {
            UnregisterEventHotKey(key)
            RemoveEventHandler(handler)
        }
        Self.active = self
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
              id.signature == Self.identifier.signature, id.id == Self.identifier.id
        else { return OSStatus(eventNotHandledErr) }
        if press.shouldFire(GetEventKind(event)) { action() }
        return noErr
    }

    func invalidate() {
        if Self.active === self { Self.active = nil }
        unregister?()
        unregister = nil
    }

    deinit {
        guard let unregister else { return }
        if Thread.isMainThread { MainActor.assumeIsolated { unregister() } }
        else { DispatchQueue.main.async { unregister() } }
    }
}
