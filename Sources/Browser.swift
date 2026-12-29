import AppKit
import WebKit

final class BrowserWindow: NSWindow {
    // The reader has no title bar. It must still receive keyboard and scroll events.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var exitReading: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, exitReading != nil, let reader = contentView as? ReaderView {
            reader.scrollWheel(with: event)
            return
        }
        if event.type == .keyDown, let exitReading {
            if event.keyCode == 53 { exitReading(); return }
            if let reader = contentView as? ReaderView, reader.handleKey(event) { return }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class Browser: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    static let normalMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
    static let normalMin = NSSize(width: 580, height: 280)
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 740),
                               styleMask: normalMask, backing: .buffered, defer: false)
    let web: WKWebView = {
        let config = WKWebViewConfiguration()
        #if SELF_TEST
        config.websiteDataStore = .nonPersistent()
        #endif
        return WKWebView(frame: .zero, configuration: config)
    }()
    let reader = ReaderView(frame: NSRect(x: 0, y: 0, width: 1040, height: 740))
    let address = AddressField(frame: NSRect(x: 0, y: 0, width: 500, height: 28))
    weak var previousItem: NSToolbarItem?
    weak var nextItem: NSToolbarItem?
    weak var refreshItem: NSToolbarItem?
    weak var readButton: NSButton?
    let settings = ReadingSettings()
    let history = BrowsingHistory()
    let homeURL = Bundle.main.url(forResource: "Home", withExtension: "html")!
    let chapterURL = Bundle.main.url(forResource: "Chapter", withExtension: "html")!
    let scriptURL = Bundle.main.url(forResource: "Extract", withExtension: "js")!
    lazy var appearancePanel = AppearancePanel(settings: settings)
    lazy var historyPanel = HistoryPanel(history: history) { [weak self] visit in
        self?.openVisit(visit)
    }
    lazy var shortcutReminder = ShortcutReminder(owner: window)
    lazy var bar = makeToolbar()
    private var observers = [NSKeyValueObservation]()
    private(set) var reading = false
    private(set) var session: ReadingSession?
    private(set) var extracting = false
    private var navigationID = 0
    private var initialReading: WKNavigation?
    private var historyURL: URL?
    private var historyUpdate: Task<Void, Never>?
    private var successfulResponse = true
    private var needsReload = false
    var failedURL: URL?
    var toggleMenuItem: NSMenuItem?
    var pinMenuItems: [NSMenuItem] = []

    override init() {
        super.init()
        window.delegate = self
        window.title = "字窗"
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.toolbar = bar
        window.minSize = Self.normalMin
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = web
        window.center()
        if let screen = window.screen {
            let visible = screen.visibleFrame
            if window.frame.height > visible.height || window.frame.width > visible.width {
                window.setFrame(window.frame.intersection(visible), display: false)
                window.center()
            }
        }
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsMagnification = true
        web.setAccessibilityLabel("网页")
        func observe<Value>(_ keyPath: KeyPath<WKWebView, Value>, metadata: Bool = false) {
            observers.append(web.observe(keyPath, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.refreshNavigation()
                    if metadata { self?.scheduleHistoryUpdate() }
                }
            })
        }
        observe(\.url, metadata: true)
        observe(\.title, metadata: true)
        observe(\.isLoading)
        observe(\.canGoBack)
        observe(\.canGoForward)
        settings.onChange = { [weak self] style in self?.applyStyle(style) }
        reader.text.onLink = { [weak self] id in self?.session?.follow(id) }
        reader.onApproachEnd = { [weak self] in self?.session?.continueDown() }
        installMenu()
        refreshNavigation()
    }

    func start(reading url: URL? = nil) {
        shortcutReminder.start()
        window.makeKeyAndOrderFront(nil)
        if let url, !url.isFileURL, canRead(url) {
            window.makeFirstResponder(web)
            initialReading = web.load(URLRequest(url: url))
        } else {
            home()
        }
    }

    // With --read, wait for the visible body, including sites that render a
    // chapter after navigation. A new navigation or a manual switch takes over.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let initialReading, initialReading === navigation else { return }
        self.initialReading = nil
        let requestID = navigationID
        Task { @MainActor in
            var previous: Article?
            for _ in 0..<36 {
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard requestID == navigationID, !reading, !extracting, window.isVisible else { return }
                guard let page = try? await extract(ignoreSelection: true), !page.truncated,
                      page.blocks.contains(where: { $0.kind != .title && $0.kind != .heading }) else { continue }
                guard requestID == navigationID, !reading, !extracting, window.isVisible else { return }
                if previous?.blocks == page.blocks {
                    enterReader(page)
                    print("Reader ready (\(page.blocks.count) text blocks).")
                    fflush(stdout)
                    return
                }
                previous = page
            }
        }
    }

    func canRead(_ url: URL) -> Bool {
        if url.isFileURL { return url.withoutFragment == homeURL || url.withoutFragment == chapterURL }
        return Navigation.isWebURL(url)
    }

    func extract(ignoreSelection: Bool = false) async throws -> Article {
        let script = "globalThis.__zcIgnoreSelection = \(ignoreSelection);\n" +
            (try String(contentsOf: scriptURL, encoding: .utf8))
        return try await withCheckedThrowingContinuation { continuation in
            // WebKit may defer script callbacks while a document is being
            // replaced. Late responses must never continue the same task twice.
            var waiting: CheckedContinuation<Article, Error>? = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                waiting?.resume(throwing: URLError(.timedOut))
                waiting = nil
            }
            web.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                waiting?.resume(with: Result { try Article.decode(result.get()) })
                waiting = nil
            }
        }
    }

    @objc func toggleReader() {
        if reading { exitReader(); return }
        guard !extracting else { return }
        extracting = true
        refreshNavigation()
        let requestID = navigationID
        Task { @MainActor in
            defer {
                extracting = false
                refreshNavigation()
            }
            do {
                let article = try await extract()
                guard requestID == navigationID else { return }
                guard !article.blocks.isEmpty else {
                    message("还没有可显示的文字", "请等正文加载完成，或选中网页里的一段文字后再试。图片和视频中的文字无法直接提取。")
                    return
                }
                if article.truncated {
                    let alert = NSAlert()
                    alert.messageText = "网页内容过长"
                    alert.informativeText = "只提取了部分文字。你也可以返回网页，先选中需要的段落。"
                    alert.addButton(withTitle: "阅读已提取的文字")
                    alert.addButton(withTitle: "返回网页")
                    guard alert.runModal() == .alertFirstButtonReturn, requestID == navigationID else { return }
                }
                enterReader(article)
            } catch {
                if requestID == navigationID {
                    message("暂时无法提取正文", "请刷新网页后重试，或选中需要阅读的文字。")
                }
            }
        }
    }

    func enterReader(_ article: Article) {
        guard !reading else { return }
        let frame = window.frame
        reading = true
        session = ReadingSession(browser: self, article: article)
        appearancePanel.orderOut(nil)
        web.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        window.makeFirstResponder(nil)
        window.contentView = reader
        window.toolbar = nil
        window.minSize = NSSize(width: 156, height: 88)
        if window.styleMask.contains(.fullScreen) {
            hideFullScreenTitlebar(true)
        } else {
            window.styleMask = [.resizable, .miniaturizable, .closable]
            window.setFrame(frame, display: false)
        }
        window.isOpaque = false
        window.ignoresMouseEvents = false
        window.hasShadow = false
        window.isMovableByWindowBackground = true
        window.exitReading = { [weak self] in self?.exitReader() }
        window.title = article.title.isEmpty ? "纯文字" : article.title
        toggleMenuItem?.title = "退出纯文字"
        reader.layoutSubtreeIfNeeded()
        reader.load(article, style: settings.style)
        applyStyle(settings.style)
        window.makeFirstResponder(reader.text)
        window.displayIfNeeded()
    }

    private func hideFullScreenTitlebar(_ hidden: Bool) {
        window.titlebarAppearsTransparent = hidden
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = hidden
        }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        if reading {
            let frame = window.frame
            window.styleMask = [.resizable, .miniaturizable, .closable]
            window.setFrame(frame, display: true)
            applyStyle(settings.style)
        }
    }

    func exitReader() {
        guard reading else { return }
        reading = false
        session?.cancel()
        session = nil
        appearancePanel.orderOut(nil)
        window.exitReading = nil
        var frame = window.frame
        window.level = .normal
        window.isMovableByWindowBackground = false
        window.backgroundColor = .windowBackgroundColor
        window.isOpaque = true
        window.hasShadow = true
        let fullScreen = window.styleMask.contains(.fullScreen)
        if !fullScreen { window.styleMask = Self.normalMask }
        hideFullScreenTitlebar(false)
        window.minSize = Self.normalMin
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        if !fullScreen {
            frame.size.width = max(frame.width, Self.normalMin.width)
            frame.size.height = max(frame.height, Self.normalMin.height)
            if let screen = window.screen {
                let visible = screen.visibleFrame
                frame.origin.x = min(max(visible.minX, frame.minX), visible.maxX - frame.width)
                frame.origin.y = min(max(visible.minY, frame.minY), visible.maxY - frame.height)
            }
            window.setFrame(frame, display: true)
        }
        fitAddress(to: window.frame.width)
        window.toolbar = bar
        bar.isVisible = true
        window.contentView = web
        if !fullScreen { window.setFrame(frame, display: true) }
        window.makeFirstResponder(web)
        web.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        if needsReload {
            needsReload = false
            web.reload()
        }
        reader.clear()
        toggleMenuItem?.title = "进入纯文字"
        refreshNavigation()
    }

    func applyStyle(_ style: ReadingStyle) {
        for item in pinMenuItems { item.state = style.pinned ? .on : .off }
        guard reading else { return }
        // Only the window fill uses alpha. The document, selection and glyphs stay opaque.
        window.backgroundColor = style.background
        window.level = style.pinned ? .floating : .normal
        reader.apply(style)
    }

    @objc func showSettings() {
        if !appearancePanel.isVisible {
            let rect = window.frame
            let screen = window.screen?.visibleFrame ?? rect
            let size = appearancePanel.frame.size
            let x = min(rect.maxX + 10, screen.maxX - size.width - 12)
            let y = min(rect.maxY - size.height - 12, screen.maxY - size.height - 12)
            appearancePanel.setFrameOrigin(NSPoint(x: max(screen.minX, x), y: max(screen.minY, y)))
        }
        appearancePanel.makeKeyAndOrderFront(nil)
    }

    @objc func togglePinned() { settings.style.pinned.toggle() }
    @objc func larger() { settings.style.size = min(48, settings.style.size + 1) }
    @objc func smaller() { settings.style.size = max(12, settings.style.size - 1) }
    @objc func resetSize() { settings.style.size = ReadingStyle().size }
    @objc func copyAll() {
        guard reading else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(reader.text.string, forType: .string)
    }

    func message(_ title: String, _ description: String) {
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = description
        alert.addButton(withTitle: "知道了")
        alert.beginSheetModal(for: window)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        navigationID += 1
        failedURL = nil
        historyUpdate?.cancel()
        historyURL = nil
        successfulResponse = true
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse {
            successfulResponse = http.statusCode < 400
        }
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        failedURL = nil
        refreshNavigation()
        if successfulResponse, let url = webView.url, Navigation.isWebURL(url) {
            historyURL = url
            history.record(url, title: webView.title)
        }
    }

    // A site can update the title or navigate using pushState after didFinish.
    // Ignore provisional URLs and coalesce changes made while rendering a page.
    private func scheduleHistoryUpdate() {
        guard let previous = historyURL else { return }
        historyUpdate?.cancel()
        if previous == web.url, !web.isLoading, history.visits.first?.title == previous.host {
            history.updateTitle(web.title, for: previous)
            return
        }
        historyUpdate = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            guard let self, let previous = self.historyURL, !self.web.isLoading,
                  let url = self.web.url, Navigation.isWebURL(url) else { return }
            if previous == url {
                self.history.updateTitle(self.web.title, for: url)
            } else {
                self.historyURL = url
                self.history.record(url, title: self.web.title)
            }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        navigationError(error as NSError)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationError(error as NSError)
    }

    private func navigationError(_ error: NSError) {
        guard error.code != NSURLErrorCancelled,
              !(error.domain == "WebKitErrorDomain" && error.code == 102) else { return }
        if reading { session?.failed(error.localizedDescription); return }
        failedURL = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        message("无法载入网页", error.localizedDescription + " 你可以检查网址或按 ⌘R 重试。")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let scheme = url.scheme?.lowercased() ?? ""
        let embedded = navigationAction.targetFrame?.isMainFrame == false
        let allowed = canRead(url)
            || (embedded && ["about", "blob", "data"].contains(scheme))
        if allowed && navigationAction.targetFrame == nil {
            decisionHandler(.cancel)
            if !reading { webView.load(navigationAction.request) }
        } else {
            decisionHandler(allowed ? .allow : .cancel)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if reading { needsReload = true }
        else { webView.reload() }
    }

    func windowWillClose(_ notification: Notification) {
        shortcutReminder.stop()
        session?.cancel()
        historyUpdate?.cancel()
        if historyPanel.isVisible { historyPanel.close() }
        if appearancePanel.isVisible { appearancePanel.close() }
    }
}
