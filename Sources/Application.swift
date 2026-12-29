import AppKit

// Reading preferences and the history file outlive a locally signed WebKit build.
enum BrowserProfile {
    static let identifier = Bundle.main.object(forInfoDictionaryKey: "ZiChuangProfileIdentifier") as? String
        ?? Bundle.main.bundleIdentifier ?? "ZiChuang"
    static let defaults = identifier == Bundle.main.bundleIdentifier
        ? UserDefaults.standard : UserDefaults(suiteName: identifier) ?? .standard
}

@MainActor
final class Application: NSObject, NSApplicationDelegate {
    var browser: Browser?
    let hideShortcut = GlobalHideShortcut()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let browser = Browser()
        self.browser = browser
        #if SELF_TEST
        browser.start()
        Task { await SelfTest(browser).run() }
        #else
        let args = CommandLine.arguments
        let url = args.count == 3 && args[1] == "--read" ? URL(string: args[2]) : nil
        browser.start(reading: url)
        hideShortcut.start()
        NSApp.activate(ignoringOtherApps: true)
        #endif
    }

    func applicationWillResignActive(_ notification: Notification) {
        browser?.shortcutReminder.reset()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        #if !SELF_TEST
        // An older copy may have owned Command-H when this one launched.
        hideShortcut.start()
        #endif
    }

    func applicationWillHide(_ notification: Notification) {
        browser?.shortcutReminder.reset()
    }

    func applicationDidHide(_ notification: Notification) {
        // If a different app owns the shortcut, keep the Dock as a way back.
        if hideShortcut.isRegistered { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationWillUnhide(_ notification: Notification) {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    func toggleVisibility() {
        guard let window = browser?.window else { return }
        if NSApp.isHidden || window.isMiniaturized || !window.isVisible {
            showWindow(window)
        } else {
            NSApp.hide(nil)
        }
    }

    private func showWindow(_ window: NSWindow) {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let window = browser?.window, sender.isHidden || !flag || window.isMiniaturized else { return true }
        showWindow(window)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        hideShortcut.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
enum ZiChuang {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = Application()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
