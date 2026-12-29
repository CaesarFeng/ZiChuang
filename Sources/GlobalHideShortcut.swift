import AppKit
import Carbon.HIToolbox

/// Keep Command-H registered while hidden, including when the app has no Dock tile.
@MainActor
final class GlobalHideShortcut {
    nonisolated static let identifier = EventHotKeyID(signature: 0x5A434849, id: 1) // ZCHI
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var held = false
    var isRegistered: Bool { hotKey != nil }

    func start() {
        guard !isRegistered else { return }
        let target = GetApplicationEventTarget()
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let result = InstallEventHandler(target, { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
                    nil, &id) == noErr,
                  id.signature == GlobalHideShortcut.identifier.signature,
                  id.id == GlobalHideShortcut.identifier.id else { return OSStatus(eventNotHandledErr) }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            DispatchQueue.main.async {
                guard let app = NSApp.delegate as? Application else { return }
                let shortcut = app.hideShortcut
                guard shortcut.isRegistered, shortcut.held != down else { return }
                shortcut.held = down
                if down { app.toggleVisibility() }
            }
            return noErr
        }, types.count, &types, nil, &handler)
        guard result == noErr else { return }

        #if SELF_TEST
        // Exercise registration without taking over Command-H on the test desktop.
        let key = kVK_F19, flags = cmdKey | optionKey | controlKey | shiftKey
        #else
        let key = kVK_ANSI_H, flags = cmdKey
        #endif
        let status = RegisterEventHotKey(UInt32(key), UInt32(flags), Self.identifier, target,
                                         OptionBits(kEventHotKeyExclusive), &hotKey)
        if status != noErr { stop() }
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        held = false
    }
}
