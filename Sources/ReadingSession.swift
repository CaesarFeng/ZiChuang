import AppKit
import WebKit

/// The page remains in the original WebKit session. Only inert text and validated
/// link destinations are presented to the transparent AppKit window.
@MainActor
final class ReadingSession {
    private unowned let browser: Browser
    private var web: WKWebView { browser.web }
    private var reader: ReaderView { browser.reader }
    private var document: Article
    private var pageURL: URL?
    private var seen = Set<URL>()
    private var pending: Task<Void, Never>?
    private var paused = false
    private var automatic = false
    private var lastScrollProbe = Date.distantPast
    var isLoading: Bool { pending != nil }

    init(browser: Browser, article: Article) {
        self.browser = browser
        document = article
        pageURL = browser.web.url
        if let url = pageURL { seen.insert(url) }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func failed(_ explanation: String) {
        guard isLoading else { return }
        cancel()
        paused = true
        if !automatic {
            browser.message("未能打开这页", explanation + " 你仍可以阅读原来的文字，或按 Esc 查看网页。")
        }
    }

    func follow(_ id: String) {
        guard !isLoading else { return }
        if let button = document.pager?.first(where: { $0.identifier == id })?.action {
            request(.button(button), append: false)
            return
        }
        guard let url = URL(string: id), browser.canRead(url) else { return }
        if let current = pageURL, let fragment = url.fragment,
           current.withoutFragment == url.withoutFragment,
           reader.jump(to: fragment.removingPercentEncoding ?? fragment) { return }
        request(.open(url), append: false)
    }

    func history(back: Bool) {
        guard !isLoading else { return }
        request(back ? .back : .forward, append: false)
    }

    func continueDown() {
        guard !paused, !isLoading, document.selection != true, !document.truncated,
              let current = pageURL else { return }
        if let next = document.next, let href = next.href {
            // Only follow same-origin next links on scroll. Never synthesize a
            // button press, submit a form or follow an arbitrary inline link.
            guard let url = URL(string: href), browser.canRead(url),
                  current.scheme == url.scheme, current.host == url.host, current.port == url.port,
                  url.withoutFragment != current.withoutFragment, !seen.contains(url) else { return }
            request(.open(url), append: true)
        } else if !current.isFileURL && Date().timeIntervalSince(lastScrollProbe) > 5 {
            lastScrollProbe = Date()
            request(.scroll, append: true)
        }
    }

    private enum Move {
        case open(URL), button(String), back, forward, scroll
    }

    private func request(_ action: Move, append: Bool) {
        automatic = append
        pending = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { pending = nil } }
            do {
                try Task.checkCancellation()
                let isScroll = try await start(action)
                let next = try await awaitContent(scroll: isScroll)
                try Task.checkCancellation()
                guard browser.reading else { return }
                if let next {
                    display(next, append: append, fromScroll: isScroll)
                } else if !isScroll {
                    failed("网页未返回可阅读的新正文。")
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed("请检查网络或在原网站查看该章节。")
            }
        }
    }

    private func start(_ action: Move) async throws -> Bool {
        switch action {
        case .open(let url):
            if url.isFileURL {
                web.loadFileURL(url, allowingReadAccessTo: browser.homeURL.deletingLastPathComponent())
            } else {
                web.load(URLRequest(url: url))
            }
        case .back: web.goBack()
        case .forward: web.goForward()
        case .button(let action):
            let clicked: Bool = try await withCheckedThrowingContinuation { continuation in
                web.callAsyncJavaScript("return globalThis.__zcTurn?.(token) === true",
                                        arguments: ["token": action], in: nil, in: .defaultClient) { result in
                    continuation.resume(returning: (try? result.get() as? Bool) == true)
                }
            }
            guard clicked else { throw URLError(.badURL) }
        case .scroll:
            // For documents with no next URL, let the site's own scroll listener
            // append text. This never clicks a page element or reads hidden data.
            let scroll = """
                (() => {
                    const root = document.scrollingElement;
                    const main = document.querySelector("article, main, [role=main], #showReading");
                    if (!root || !main) return false;
                    let area = main;
                    while (area !== root && area.parentElement &&
                        !(area.scrollHeight > area.clientHeight + 4 &&
                          /auto|scroll/.test(getComputedStyle(area).overflowY))) area = area.parentElement;
                    if (area.scrollHeight <= area.clientHeight + 4) return false;
                    area.scrollTo({top: area.scrollHeight, behavior: 'instant'});
                    return true;
                })()
                """
            let moved = try await web.evaluateJavaScript(scroll)
            guard moved as? Bool == true else { throw CancellationError() }
            return true
        }
        return false
    }

    private func awaitContent(scroll: Bool) async throws -> Article? {
        var last: Article?
        let before = document.blocks.map(\.text)
        for i in 0..<(scroll ? 10 : 36) {
            try await Task.sleep(nanoseconds: i < 5 ? 145_000_000 : 380_000_000)
            guard browser.reading else { return nil }
            if web.isLoading && web.url == pageURL && i < 12 { continue }
            guard let candidate = try? await browser.extract(ignoreSelection: true),
                  !candidate.blocks.isEmpty else { continue }
            let texts = candidate.blocks.map(\.text)
            guard texts != before else { continue }
            // Wait for a stable document so that a loading label or an empty
            // chapter skeleton is not added as the next page.
            if texts == last?.blocks.map(\.text) {
                if scroll && web.url == pageURL && texts.count <= before.count &&
                    texts.joined().count <= before.joined().count { continue }
                return candidate
            }
            last = candidate
        }
        return nil
    }

    private func display(_ page: Article, append: Bool, fromScroll: Bool) {
        let url = web.url
        if append, !fromScroll, let url, seen.contains(url) { paused = true; return }
        var combined = page
        if append, let visible = reader.article, visible.blocks.count < 12000,
           reader.text.string.utf16.count < 750000 {
            let old = document.blocks.map(\.text)
            let new = page.blocks.map(\.text)
            if new.starts(with: old) {
                combined.blocks = visible.blocks.dropLast(old.count) + page.blocks
            } else {
                combined.blocks = visible.blocks + page.blocks
            }
            reader.extend(combined, style: browser.settings.style)
        } else {
            seen.removeAll()
            reader.load(page, style: browser.settings.style)
            if let fragment = url?.fragment { reader.jump(to: fragment.removingPercentEncoding ?? fragment) }
        }
        if let url { seen.insert(url) }
        paused = false
        pageURL = url
        document = page
        browser.window.title = page.title.isEmpty ? "纯文字" : page.title
    }
}

extension URL {
    var withoutFragment: URL {
        var parts = URLComponents(url: self, resolvingAgainstBaseURL: true)
        parts?.fragment = nil
        return parts?.url ?? self
    }
}
