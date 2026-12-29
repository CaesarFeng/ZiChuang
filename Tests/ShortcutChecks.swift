import AppKit

extension SelfTest {
    func shortcutChecks() async throws {
        let b = browser
        let reminder = b.shortcutReminder
        let panel = reminder.panel
        let savedStyle = b.settings.style
        let savedFrame = b.window.frame
        let originalPage = b.web.url
        defer {
            reminder.reset()
            if b.reading { b.exitReader() }
            b.settings.style = savedStyle
            b.window.setFrame(savedFrame, display: true)
        }

        // Exercise modifier routing inside this app, never posting input to
        // the desktop. Keep Command-C out of the actual clipboard responder.
        func send(_ flags: NSEvent.ModifierFlags, _ code: UInt16 = 55, key: String? = nil) throws {
            guard let event = NSEvent.keyEvent(with: key == nil ? .flagsChanged : .keyDown,
                    location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: b.window.windowNumber, context: nil,
                    characters: key ?? "", charactersIgnoringModifiers: key ?? "",
                    isARepeat: false, keyCode: code) else {
                throw Failed("could not create local keyboard event")
            }
            if key == nil { NSApp.sendEvent(event) }
            else { reminder.handle(event) }
        }

        b.window.makeKeyAndOrderFront(nil)
        reminder.reset()
        try send(.command)
        try await wait(60)
        try check(!panel.isVisible, "Command alone has a hold delay")
        try send([])
        try await wait(450)
        try check(!panel.isVisible, "tapping Command cancels the pending reminder")

        try send(.command)
        try send(.command, 8, key: "c")
        try await wait(450)
        try check(!panel.isVisible, "Command-C does not show the reminder")
        try send([])

        try send(.command)
        try send([.command, .shift], 56)
        try await wait(450)
        try check(!panel.isVisible, "adding Shift cancels the pending reminder")
        try send(.shift)
        try send([], 56)

        try send(.command)
        try await wait(500)
        try check(panel.isVisible && !panel.isKeyWindow && !b.reading && b.web.url == originalPage,
                  "holding Command shows the reminder over the current page without taking focus")
        guard let view = panel.contentView else { throw Failed("shortcut reminder has no content") }
        try screenshot(view, "Shortcuts")
        try send([])
        try await wait(80)
        try check(!panel.isVisible, "releasing Command dismisses the reminder")

        try send(.command, 54)
        try await wait(450)
        try check(panel.isVisible, "right Command can also show the reminder")
        try send(.command, 8, key: "c")
        try await wait(450)
        try check(!panel.isVisible, "using another key hides the reminder until Command is released")
        try send([], 54)

        try send(.command)
        reminder.reset()
        try await wait(450)
        try check(!panel.isVisible, "deactivation cancels the hold timer")
        try send(.command)
        try await wait(450)
        try check(panel.isVisible, "a new hold works after reset")
        reminder.reset()
        try await wait(80)
        try check(!panel.isVisible, "deactivation dismisses an already visible reminder")

        b.settings.style.transparency = 100
        b.settings.style.pinned = true
        b.window.setFrame(NSRect(origin: savedFrame.origin, size: NSSize(width: 640, height: 330)),
                          display: true)
        b.toggleReader()
        try await until { b.reading }
        try await wait()
        b.reader.scrollTo(100)
        let position = b.reader.clip.bounds.origin
        let responder = b.window.firstResponder
        let contents = b.reader.text.string
        try check(position.y > 0 && b.window.backgroundColor.alphaComponent == 0 &&
                  b.window.level == .floating, "using a scrolled, transparent, pinned reader")
        try send(.command)
        try await wait(500)
        try check(panel.isVisible && panel.level.rawValue >= b.window.level.rawValue &&
                  !panel.isKeyWindow && b.window.firstResponder === responder,
                  "reminder is above the pinned reader without stealing focus")
        try send([])
        try await wait(80)
        try check(!panel.isVisible && b.reading && b.window.toolbar == nil &&
                  b.reader.clip.bounds.origin == position && b.reader.text.string == contents &&
                  b.window.firstResponder === responder,
                  "release preserves the reader, selection focus and exact scroll position")
    }
}
