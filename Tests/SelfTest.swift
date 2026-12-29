import AppKit
import WebKit

// In-process test double only. No input is posted to the user's desktop.
private final class TestWheel: NSEvent {
    override var type: NSEvent.EventType { .scrollWheel }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var scrollingDeltaY: CGFloat { -38 }
}

@MainActor
final class SelfTest {
    let browser: Browser
    let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build", isDirectory: true)
    var count = 0
    struct Failed: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }

    init(_ browser: Browser) { self.browser = browser }

    func check(_ ok: Bool, _ message: String) throws {
        if !ok { throw Failed(message) }
        count += 1
        print("PASS \(message)")
        fflush(stdout)
    }

    func wait(_ ms: UInt64 = 180) async throws {
        try await Task.sleep(nanoseconds: ms * 1_000_000)
    }

    func until(_ test: () -> Bool) async throws {
        for _ in 0...120 {
            if test() { return }
            try await wait(75)
        }
        throw Failed("timeout: \(browser.web.url?.absoluteString ?? "nil"), \(browser.web.title ?? "no title")")
    }

    func screenshot(_ view: NSView, _ name: String) throws {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw Failed("no bitmap")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let png = bitmap.representation(using: .png, properties: [:]) {
            try png.write(to: output.appendingPathComponent(name + ".png"))
        }
    }

    func webScreenshot() async throws {
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 550
        let image = try await browser.web.takeSnapshot(configuration: configuration)
        if let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try png.write(to: output.appendingPathComponent("Home.png"))
        }
    }

    func run() async {
        setbuf(stdout, nil)
        print("Starting WebKit checks")
        DispatchQueue.global().asyncAfter(deadline: .now() + 140) { exit(124) }
        do {
            if Bundle.main.bundleIdentifier == "local.zichuang.webcheck" && CommandLine.arguments.count > 2 && CommandLine.arguments[1] == "--live" {
                try await liveTest(URL(string: CommandLine.arguments[2])!)
            } else {
                try await test()
            }
            print("All \(count) checks passed")
            fflush(stdout)
            exit(0)
        } catch {
            print("FAILED: \(error)")
            fflush(stdout)
            exit(1)
        }
    }

    func test() async throws {
        let b = browser, web = b.web, win = b.window, text = b.reader.text
        b.settings.style = ReadingStyle()
        try check(Navigation.destination("  example.com/a?q=10 ")?.absoluteString == "https://example.com/a?q=10", "HTTPS default")
        try check(Navigation.destination("localhost:8080/test")?.absoluteString == "http://localhost:8080/test", "local development URL")
        try check(Navigation.destination("雾 里 + & #")?.absoluteString.contains("%2B%20%26%20%23") == true, "encoded search")
        try check(Navigation.destination("javascript:alert(1)") == nil && Navigation.destination("file:///a") == nil, "reject non-web schemes")
        try await until { !web.isLoading && web.title?.contains("雾散以前") == true }
        try await wait(400)
        let imageWidth = try await web.evaluateJavaScript("document.images[0].naturalWidth") as? Int ?? 0
        try check(imageWidth > 0, "local SVG loaded")
        print("window \(win.frame) address \(b.address.frame) button \(String(describing:b.readButton?.frame))")
        try await webScreenshot()
        if let chrome = win.contentView?.superview { try screenshot(chrome, "NormalWindow") }
        try check(b.address.window == win && b.address.frame.width >= 130 && b.readButton?.window == win, "visible navigation controls")
        print("toolbar", b.bar.visibleItems?.map { $0.itemIdentifier.rawValue } ?? [])
        try check(b.bar.visibleItems?.contains { $0.itemIdentifier.rawValue == "colors" } == true, "palette visible")
        try check(b.bar.visibleItems?.contains { $0.itemIdentifier.rawValue == "history" && $0.image != nil } == true,
                  "history button visible")
        let article = try await b.extract()
        print("Home article", article.blocks.map { String($0.text.prefix(10)) })
        try check(article.blocks.first?.text == "雾散以前" && article.blocks.count == 9, "clean home article")
        let originalFrame = win.frame
        b.readButton?.performClick(nil)
        try await until { b.reading }
        try await wait(300)
        try screenshot(b.reader, "Reader")
        try check(web.window == nil && win.toolbar == nil && !win.styleMask.contains(.titled), "no web or titlebar in reader")
        try check(win.frame == originalFrame && win.styleMask.contains(.resizable), "preserves size and permits resize")
        try check(!b.reader.hasVerticalScroller && !b.reader.hasHorizontalScroller && !text.drawsBackground && !b.reader.drawsBackground, "text surface has no chrome")
        try check(text.string.hasPrefix("雾散以前") && !text.string.contains("⌘"), "only article in reader")
        let wideHeight = text.frame.height
        win.setFrame(NSRect(x: 120, y: 170, width: 310, height: 360), display: true)
        try await wait(250)
        print("wide height \(wideHeight) narrow \(text.frame), container \(String(describing: text.textContainer?.size))")
        try check(text.frame.width <= 311 && text.frame.height > wideHeight, "wrap to narrow window")
        try screenshot(b.reader, "Narrow")
        text.scrollToEndOfDocument(nil)
        try await wait()
        try check(b.reader.contentView.bounds.minY > 200, "can scroll without scroller")
        b.settings.style.size = 25
        b.settings.style.serif = true
        b.settings.style.ink = RGB(0x153B82)
        b.settings.style.paper = RGB(0xDFE1F2)
        b.settings.style.transparency = 62
        b.settings.style.pinned = true
        try await wait()
        try check(abs(win.backgroundColor.alphaComponent - 0.38) < 0.001 && win.alphaValue == 1, "only background alpha changes")
        try check(win.level == .floating && !win.isOpaque && !win.hasShadow, "floating transparent window")
        try check(ReadingSettings().style == b.settings.style, "preferences persisted")
        b.settings.style.transparency = 100
        let color = text.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let font = text.textStorage?.attribute(.font, at: 30, effectiveRange: nil) as? NSFont
        try check(win.backgroundColor.alphaComponent == 0 && color?.alphaComponent == 1 && color == b.settings.style.ink.ns,
                  "transparent background and fully opaque custom text")
        try check(font?.pointSize == 25 && (font?.fontName.contains("Song") ?? false), "font and size updated")
        try screenshot(b.reader, "Transparent")
        let clip = b.reader.clip
        try check(!win.ignoresMouseEvents && clip.hasHitSurface && win.isMovableByWindowBackground,
                  "transparent window accepts pointer input")
        try check(text.shouldDrag(at: NSPoint(x: 6, y: 75)) &&
                  text.shouldDrag(at: NSPoint(x: text.frame.width - 8, y: 100)), "both margins initiate drag")
        if let bitmap = clip.bitmapImageRepForCachingDisplay(in: clip.bounds) {
            clip.cacheDisplay(in: clip.bounds, to: bitmap)
            let alpha = bitmap.colorAt(x: 4, y: 4)?.alphaComponent ?? 0
            print("clear hit surface alpha", alpha)
            try check(alpha > 0 && alpha < 0.01, "transparent margin has a minimal hit surface")
        }
        press(115)
        win.sendEvent(TestWheel())
        try check(abs(clip.bounds.minY - 38) < 1, "wheel routed to transparent text window")
        press(115)
        press(125)
        let oneLine = clip.bounds.minY
        try check(oneLine > 0 && oneLine < 65, "arrow down scrolls one line")
        press(126)
        try check(clip.bounds.minY < 1, "arrow up")
        press(49)
        try check(clip.bounds.minY > oneLine, "space pages down")
        press(49, shift: true)
        try check(clip.bounds.minY < 1, "shift-space pages up")
        press(121)
        try check(clip.bounds.minY > oneLine, "page down")
        press(116)
        try check(clip.bounds.minY < 1, "page up")
        press(119)
        let beforeAppend = clip.bounds.minY
        try await until { b.session?.isLoading == false }
        try check(text.string.contains("雾散以前") && text.string.contains("风到对岸") && b.reading, "scroll appends local second chapter")
        try check(clip.bounds.minY == beforeAppend && b.reader.bottom > beforeAppend, "exact location across append")
        try clickText("渡口")
        try await until { b.session?.isLoading == false }
        try check(web.url == b.homeURL && b.reading && !text.string.contains("风到对岸"), "inline link stays in reader")
        try clickText("下一章")
        try await until { b.session?.isLoading == false }
        try check(web.url == b.chapterURL && text.string.hasPrefix("风到对岸"), "next chapter click")
        try clickText("上一章")
        try await until { b.session?.isLoading == false }
        try check(web.url == b.homeURL && text.string.hasPrefix("雾散以前"), "previous chapter click")
        b.showSettings()
        try await wait(280)
        try check(b.appearancePanel.isVisible && b.appearancePanel.contentView!.bounds.height > 300, "settings open in reader")
        try screenshot(b.appearancePanel.contentView!, "Settings")
        b.appearancePanel.close()
        win.makeKeyAndOrderFront(nil)
        let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
                                   windowNumber: win.windowNumber, context: nil, characters: "\u{1B}",
                                   charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)!
        win.sendEvent(esc)
        try await wait()
        try check(!b.reading && win.toolbar?.isVisible == true && web.window == win && win.level == .normal, "Esc returns to page")
        print("minimum width \(win.frame.width), address \(b.address.frame), read button \(String(describing:b.readButton?.frame))")
        print("small toolbar", b.bar.visibleItems?.map { $0.itemIdentifier.rawValue } ?? [])
        try check(win.frame.width >= Browser.normalMin.width && b.address.window != nil, "bar fits when leaving tiny reader")
        try check(b.history.visits.isEmpty, "bundled examples stay out of history")
        b.focusLocation()
        try check(b.address.currentEditor() != nil, "focus address")
        win.setFrame(originalFrame, display: true)
        b.settings.style = ReadingStyle()
        let port = CommandLine.arguments[1]
        let base = "127.0.0.1:\(port)"
        let url = URL(string: "http://\(base)/fixture")!
        b.address.stringValue = base + "/fixture"
        b.submitAddress()
        try await until { web.url == url && !web.isLoading && web.title?.contains("窗前的风") == true }
        try check(b.address.stringValue == url.absoluteString, "address bar loads a real HTTP page")
        let result = try await b.extract()
        let data = try Data(contentsOf: Bundle.main.url(forResource: "extraction", withExtension: "json")!)
        let expected = try JSONDecoder().decode(Article.self, from: data)
        if result.blocks != expected.blocks { print("received \(result.blocks)") }
        try check(result.blocks == expected.blocks && !result.truncated && result.title == expected.title, "WKWebView mixed-content fixture")
        _ = try await web.evaluateJavaScript("""
        (() => { const r = document.createRange(); r.selectNodeContents(document.querySelector('#select-me em'));
          getSelection().removeAllRanges(); getSelection().addRange(r); return true; })()
        """)
        b.readButton?.performClick(nil)
        try await until { b.reading }
        try check(text.string == "竹林", "selected text only")
        b.toggleReader()
        try await wait()
        try check(web.url == url && b.address.window == win && b.readButton?.isEnabled == true, "second toggle preserves same page")
        b.back()
        try await until { web.url == b.homeURL && !web.isLoading }
        try check(web.canGoForward, "back and forward history")
        b.forward()
        try await until { web.url == url && !web.isLoading }
        b.focusLocation()
        b.address.stringValue = base + "/dynamic"
        b.submitAddress()
        try await until { web.title == "加载完毕" }
        let dynamic = try await b.extract()
        try check(dynamic.blocks.count == 41 && dynamic.blocks.last?.text == "第40段，湖面起了涟漪。", "dynamic text after page load")
        _ = try await web.evaluateJavaScript("window.scrollTo(0, 300); window.scrollY")
        try await wait()
        let offset = try await web.evaluateJavaScript("window.scrollY") as? Double ?? 0
        b.toggleReader()
        try await until { b.reading }
        try check(text.string.contains("第40段") && !text.string.contains("前往测试文章"), "text-only dynamic page")
        b.exitReader()
        try await wait()
        let after = try await web.evaluateJavaScript("window.scrollY") as? Double ?? 0
        try check(offset > 0 && abs(offset - after) < 2, "page scroll restored")
        _ = try await web.evaluateJavaScript("document.querySelector('a').click(); true")
        try await until { web.url == url && !web.isLoading }
        try check(web.title?.contains("窗前的风") == true, "target blank opens in the same window")
        _ = try await web.evaluateJavaScript("document.body.innerHTML='<nav>首页</nav><img alt=图><button>订阅</button>'; true")
        let empty = try await b.extract()
        try check(empty.blocks.isEmpty, "no reader content on an image-only page")
        b.focusLocation()
        b.address.stringValue = base + "/pages"
        b.submitAddress()
        try await until { !web.isLoading && web.title == "阅读跳转" }
        b.toggleReader()
        try await until { b.reading }
        let dataStore = text.textStorage!
        let content = text.string as NSString
        func linked(_ word: String, last: Bool = false) -> Bool {
            let range = content.range(of: word, options: last ? .backwards : [])
            return range.location != NSNotFound && dataStore.attribute(.link, at: range.location, effectiveRange: nil) != nil
        }
        try check(!linked("重名") && linked("重名", last: true) && linked("动态页"), "link offsets after emoji, nested elements, repeated text and list prefix")
        try check(!linked("本地") && !linked("无效") && !text.string.contains("下一章"), "no local files, script URLs or hidden pagination")
        try check(b.reader.jump(to: "target") && linked("2") && linked("下一页"), "same-page targets, page numbers and button")
        try clickText("下一页")
        try await until { b.session?.isLoading == false }
        try check(text.string.hasPrefix("新的一页") && b.reading, "JS page control works in original document")
        b.exitReader()
        b.focusLocation()
        b.address.stringValue = base + "/infinite"
        b.submitAddress()
        try await until { !web.isLoading && web.title == "滚动续读" }
        b.toggleReader()
        try await until { b.reading }
        press(119)
        try await until { b.session?.isLoading == false }
        try check(text.string.contains("滚动后才出现") && text.string.components(separatedBy: "第25段正文").count == 2,
                  "pass scroll to dynamic website without duplicating old text")
        b.exitReader()
        b.start(reading: URL(string: "http://\(base)/dynamic"))
        try await until { b.reading }
        try check(text.string.contains("第40段") && b.window.toolbar == nil, "direct reading waits for loaded text")
        b.exitReader()
        b.start(reading: URL(string: "file:///tmp/unsupported-file"))
        try await until { web.url == b.homeURL && !web.isLoading }
        try check(!b.reading, "direct reading cannot load arbitrary local files")
        try await shortcutChecks()
        try await historyChecks(base: "http://\(base)")
        try await globalHideChecks()
        print("Screenshots \(output.path)")
    }
}
