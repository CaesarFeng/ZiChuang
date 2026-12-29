import AppKit

@MainActor
final class Application: NSObject, NSApplicationDelegate {
    var browser: Browser?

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
        NSApp.activate(ignoringOtherApps: true)
        #endif
    }

    func applicationWillResignActive(_ notification: Notification) {
        browser?.shortcutReminder.reset()
    }

    func applicationWillHide(_ notification: Notification) {
        browser?.shortcutReminder.reset()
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
