import AppKit
import Carbon.HIToolbox

extension SelfTest {
    func globalHideChecks() async throws {
        guard let app = NSApp.delegate as? Application else { throw Failed("missing application delegate") }
        let shortcut = app.hideShortcut
        let style = browser.settings.style
        let frame = browser.window.frame
        defer {
            if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
            if NSApp.isHidden { NSApp.unhideWithoutActivation() }
            shortcut.stop()
            browser.exitReader()
            browser.settings.style = style
            browser.window.setFrame(frame, display: true)
        }
        browser.home()
        try await until { browser.web.url == browser.homeURL && !browser.web.isLoading }
        browser.settings.style.pinned = true
        browser.window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: 640, height: 330)), display: true)
        browser.toggleReader()
        try await until { browser.reading }
        try await wait()
        browser.reader.scrollTo(100)
        let position = browser.reader.clip.bounds.origin
        let contents = browser.reader.text.string
        shortcut.start()
        try check(shortcut.isRegistered && position.y > 0 && NSApp.activationPolicy() == .regular,
                  "registered the isolated test shortcut in a scrolled reader")

        for cycle in 1...2 {
            try sendToggleEvent(repeatPress: cycle == 1)
            try await until { NSApp.isHidden && NSApp.activationPolicy() == .accessory }
            try check(shortcut.isRegistered && !browser.window.isMiniaturized,
                      "hide \(cycle) removes the Dock icon and keeps the global shortcut active")
            try sendToggleEvent()
            try await until { !NSApp.isHidden && NSApp.activationPolicy() == .regular && browser.window.isVisible }
            try await wait()
            try check(shortcut.isRegistered && browser.reading && browser.window.level == .floating &&
                      browser.reader.text.string == contents && browser.reader.clip.bounds.origin == position,
                      "show \(cycle) restores the Dock icon, pinned reader and scroll position")
        }
        shortcut.stop()
        browser.toggleApplicationVisibility()
        try await until { NSApp.isHidden }
        try check(NSApp.activationPolicy() == .regular, "without a global shortcut, keep the Dock entry for recovery")
        _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        try await until { !NSApp.isHidden && browser.window.isVisible }
        try check(browser.reading && browser.reader.clip.bounds.origin == position, "reopening also restores the same view")
    }

    // Send only a Carbon hot-key ID to our own app, never a desktop key press.
    private func sendToggleEvent(repeatPress: Bool = false) throws {
        try sendHotKeyEvent(UInt32(kEventHotKeyPressed))
        if repeatPress { try sendHotKeyEvent(UInt32(kEventHotKeyPressed)) }
        try sendHotKeyEvent(UInt32(kEventHotKeyReleased))
    }

    private func sendHotKeyEvent(_ kind: UInt32) throws {
        var event: EventRef?
        guard CreateEvent(nil, OSType(kEventClassKeyboard), kind,
                          GetCurrentEventTime(), 0, &event) == noErr, let event else {
            throw Failed("could not create the local hot-key event")
        }
        defer { ReleaseEvent(event) }
        var id = GlobalHideShortcut.identifier
        guard SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                MemoryLayout<EventHotKeyID>.size, &id) == noErr,
              SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr else {
            throw Failed("could not dispatch the local hot-key event")
        }
    }
}
