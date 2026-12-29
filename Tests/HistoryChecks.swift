import AppKit
import WebKit

extension SelfTest {
    private func historyStorageChecks() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("history.json")
        let history = BrowsingHistory(file: file)
        for input in ["file:///tmp/test", "about:blank", "javascript:alert(1)", "https://user:pass@example.org/"] {
            history.record(URL(string: input)!, title: "不应保存")
        }
        try check(history.visits.isEmpty, "no local, script, or credential-bearing URLs")
        let url = URL(string: "https://example.org/%E4%B8%AD%E6%96%87")!
        history.record(url, title: "   ")
        try check(history.visits.first?.title == "example.org" && history.matching("中文").count == 1,
                  "host fallback and decoded URL search")
        history.record(url, title: "第一行\n   第二行")
        let restored = BrowsingHistory(file: file)
        try check(restored.visits == history.visits && restored.visits.count == 1 &&
                  restored.visits.first?.title == "第一行 第二行", "repeated visit saved once with its updated title and time")
        restored.remove(restored.visits[0])
        try check(BrowsingHistory(file: file).visits.isEmpty, "deletion persists across launches")
        restored.record(url, title: "新记录")
        restored.clear()
        try check(BrowsingHistory(file: file).visits.isEmpty, "clearing persists across launches")

        let bounded = BrowsingHistory(file: nil)
        for index in 0...BrowsingHistory.limit {
            bounded.record(URL(string: "https://example.org/\(index)")!, title: "Title")
        }
        try check(bounded.visits.count == BrowsingHistory.limit && bounded.visits.last?.url.path == "/1",
                  "history drops the oldest entry at the limit")
    }

    func historyChecks(base: String) async throws {
        try historyStorageChecks()
        let b = browser, web = b.web, history = b.history, panel = b.historyPanel
        try check(history.visits.map { $0.url.path } == ["/dynamic", "/infinite", "/pages", "/fixture"],
                  "newest visits first across reloads, links, back, forward and direct reading")
        try check(history.visits.first?.title == "加载完毕" && history.matching("  FIXTURE ").count == 1,
                  "late page title and case-insensitive URL search")
        b.toggleReader()
        try await until { b.reading }
        b.reader.scrollTo(90)
        let position = b.reader.clip.bounds.origin
        func pressInHistory(_ keyCode: UInt16, _ key: String) {
            panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode)!)
        }
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: b.window.windowNumber,
            context: nil, characters: "y", charactersIgnoringModifiers: "y", isARepeat: false, keyCode: 16)!
        try check(NSApp.mainMenu?.performKeyEquivalent(with: event) == true, "Command-Y opens history")
        try await wait(300)
        try check(panel.isVisible && panel.table.numberOfRows == 4 && panel.search.currentEditor() != nil,
                  "history opens in reader with search focused")
        try screenshot(panel.contentView!, "History")
        pressInHistory(53, "\u{1B}")
        try check(!panel.isVisible && b.reading && position == b.reader.clip.bounds.origin,
                  "dismissing history preserves the reader and scroll position")
        b.showHistory()
        try await wait()
        guard let editor = panel.search.currentEditor() as? NSTextView else { throw Failed("search has no editor") }
        editor.insertText("窗前", replacementRange: editor.selectedRange())
        try await until { panel.table.numberOfRows == 1 }
        try check(panel.isVisible, "filter history by title")
        pressInHistory(125, "\u{F701}")
        try check(panel.table.selectedRow == 0, "arrow key selects a search result")
        pressInHistory(36, "\r")
        try await until { !b.reading && web.url?.path == "/fixture" && !web.isLoading }
        try check(!panel.isVisible && history.visits.count == 4 && history.visits.first?.url == web.url,
                  "Return opens the matched page and moves it to the top")
        b.showHistory()
        try await wait()
        func rowButton(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton { return button }
            return view.subviews.compactMap(rowButton).first
        }
        guard let row = panel.table.view(atColumn: 0, row: 0, makeIfNecessary: true),
              let button = rowButton(row) else { throw Failed("missing delete button") }
        button.performClick(nil)
        try await until { panel.table.numberOfRows == 3 }
        _ = try await web.evaluateJavaScript("document.title = '稍后到达的标题'")
        try await wait(400)
        try check(history.matching("fixture").isEmpty && panel.isVisible, "title changes cannot undo deletion")
        _ = try await web.evaluateJavaScript("history.pushState({}, '', '/next'); document.title = '下一章'")
        try await until { history.visits.first?.title == "下一章" && panel.table.numberOfRows == 4 }
        try check(history.visits.first?.url.path == "/next", "in-page navigation updates the list")
        web.load(URLRequest(url: URL(string: base + "/missing")!))
        try await until { web.url?.path == "/missing" && !web.isLoading }
        try await wait(350)
        try check(history.visits.count == 4 && history.matching("missing").isEmpty, "HTTP errors excluded")
        for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn] {
            panel.confirmClear()
            try await until { panel.attachedSheet != nil }
            panel.endSheet(panel.attachedSheet!, returnCode: response)
            try await until { panel.attachedSheet == nil }
            try await wait()
            try check(history.visits.count == (response == .alertFirstButtonReturn ? 4 : 0),
                      "clear history only after confirmation")
        }
        try screenshot(panel.contentView!, "HistoryEmpty")
        panel.close()
    }
}
