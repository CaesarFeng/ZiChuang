import AppKit
import WebKit

extension SelfTest {
    func press(_ code: UInt16, shift: Bool = false) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                                    timestamp: ProcessInfo.processInfo.systemUptime,
                                    windowNumber: browser.window.windowNumber, context: nil, characters: "",
                                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        browser.window.sendEvent(event)
    }

    func clickText(_ label: String) throws {
        let text = browser.reader.text
        let range = (text.string as NSString).range(of: label, options: .backwards)
        guard range.location != NSNotFound,
              let value = text.textStorage?.attribute(.link, at: range.location, effectiveRange: nil)
        else { throw Failed("missing active link: " + label) }
        text.clicked(onLink: value, at: range.location)
    }

    // Opt-in only. Check the public, visible reader; do not save the chapter text.
    func liveTest(_ start: URL) async throws {
        let b = browser, web = b.web, reader = b.reader
        try await until { !web.isLoading && web.url == b.homeURL }
        NSApp.activate(ignoringOtherApps: true)
        b.window.makeKeyAndOrderFront(nil)
        print("Opening chapter in isolated session")
        b.focusLocation()
        b.address.stringValue = start.absoluteString
        b.submitAddress()
        try await until { web.url?.host == start.host && web.title?.contains("章") == true }
        print("Chapter navigation complete")
        for tick in 0..<90 {
            if !web.isLoading || web.estimatedProgress > 0.85 { break }
            if tick % 15 == 6 {
                print("Waiting for initial page", tick, web.estimatedProgress, b.window.attachedSheet != nil)
            }
            try await wait(1000)
        }
        print("Reading visible blocks")
        var loaded: Article?
        for _ in 0..<15 {
            print("WebKit progress", web.estimatedProgress, "loading", web.isLoading)
            loaded = try? await b.extract()
            if loaded?.blocks.isEmpty == false { break }
            try await wait(550)
        }
        guard let current = loaded else { throw Failed("No visible chapter returned by WebKit") }
        print("visible blocks", current.blocks.count, "pager", current.pager?.compactMap(\.direction) ?? [])
        try check(current.blocks.reduce(0) { $0+$1.text.count } > 100, "live page has visible text")
        try check(current.blocks.first?.kind == .title && current.next?.href != nil, "chapter and same-book next URL found")
        b.settings.style = ReadingStyle()
        b.settings.style.transparency = 100
        b.toggleReader()
        try await until { b.reading }
        try await wait(330)
        let firstTitle = reader.article!.blocks[0].text
        for step in 1...2 {
            let before = reader.article!.blocks
            let nextURL = reader.article?.next?.href
            for _ in 0..<120 {
                press(49)
                if b.session?.isLoading == true { break }
            }
            let y = reader.clip.bounds.minY
            try check(b.session?.isLoading == true, "space approaches chapter end \(step)")
            try await until { b.session?.isLoading != true }
            let after = reader.article!.blocks
            print("chapter step", step, "blocks", before.count, "→", after.count,
                  "offset", y, reader.clip.bounds.minY, "bottom", reader.bottom)
            try check(after.count > before.count + 5 && after.starts(with: before), "chapter appended without changing prior paragraphs")
            try check(reader.clip.bounds.minY == y && reader.bottom > y + 200, "no jump at the boundary")
            try check(web.url?.absoluteString == nextURL && b.reading && b.window.toolbar == nil, "followed the site's real next URL with no toolbar")
            try check(Set(after.filter { $0.kind == .title }.map(\.text)).count == step + 1, "distinct chapter headings")
            try check(after.filter { $0.text == firstTitle }.count == 1 && reader.clip.hasHitSurface, "no duplicate and transparency interaction retained")
        }
        press(115)
        try check(reader.clip.bounds.minY == 0, "scroll up to original chapter")
        try clickText("上一章")
        try await until { b.session?.isLoading == false }
        try check(b.reading && reader.article?.blocks.filter { $0.kind == .title }.count == 1,
                  "manual previous chapter remains in reader")
        b.exitReader()
        try check(web.window == b.window && !b.reading, "Esc restores current website")
        b.settings.style = ReadingStyle()
    }
}
