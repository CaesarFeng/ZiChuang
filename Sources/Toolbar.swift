import AppKit
import WebKit

private extension NSToolbarItem.Identifier {
    static let previous = Self("previous"), next = Self("next"), refresh = Self("refresh")
    static let home = Self("home"), location = Self("location"), read = Self("read"), colors = Self("colors")
    static let history = Self("history")
}

final class AddressField: NSTextField {
    var preferredWidth: CGFloat = 400 {
        didSet { if preferredWidth != oldValue { invalidateIntrinsicContentSize() } }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: preferredWidth, height: max(28, super.intrinsicContentSize.height))
    }
}

extension Browser: NSToolbarDelegate, NSTextFieldDelegate {
    // NSToolbar overflows an item before it compresses a custom view.
    func fitAddress(to width: CGFloat) {
        address.preferredWidth = min(920, max(130, floor(width - 490)))
        address.placeholderString = width < 670 ? "网址或搜索" : "输入网址或搜索（必应）"
    }

    func windowDidResize(_ notification: Notification) {
        if !reading { fitAddress(to: window.frame.width) }
    }

    func makeToolbar() -> NSToolbar {
        address.isBezeled = true
        address.bezelStyle = .roundedBezel
        fitAddress(to: window.frame.width)
        address.font = .systemFont(ofSize: 14)
        address.usesSingleLineMode = true
        address.lineBreakMode = .byTruncatingTail
        address.cell?.isScrollable = true
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        address.setContentHuggingPriority(.defaultLow, for: .horizontal)
        address.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        address.setAccessibilityLabel("网址或搜索")
        address.target = self
        address.action = #selector(submitAddress)
        address.delegate = self
        let toolbar = NSToolbar(identifier: "BrowserBar")
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconOnly
        toolbar.delegate = self
        return toolbar
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.previous, .next, .refresh, .home, .history, .flexibleSpace, .location, .flexibleSpace, .read, .colors]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        item.autovalidates = false
        func configure(_ label: String, _ symbol: String, _ selector: Selector) {
            item.label = label
            item.toolTip = label
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            item.target = self
            item.action = selector
        }
        switch id {
        case .previous:
            configure("后退", "chevron.left", #selector(back))
            item.isNavigational = true
            previousItem = item
        case .next:
            configure("前进", "chevron.right", #selector(forward))
            item.isNavigational = true
            nextItem = item
        case .refresh:
            configure("刷新", "arrow.clockwise", #selector(reloadOrStop))
            refreshItem = item
        case .home:
            configure("回到示例页", "house", #selector(home))
            item.visibilityPriority = .low
        case .history:
            configure("历史记录（⌘Y）", "clock.arrow.circlepath", #selector(showHistory))
            item.visibilityPriority = .high
        case .location:
            item.label = "地址"
            item.view = address
            item.visibilityPriority = .user
        case .read:
            item.label = "纯文字"
            let image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil)!
            let button = NSButton(title: " 纯文字", image: image, target: self, action: #selector(toggleReader))
            button.bezelStyle = .rounded
            button.imagePosition = .imageLeading
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.bezelColor = NSColor(srgbRed: 0.02, green: 0.45, blue: 0.45, alpha: 1)
            if #available(macOS 26.0, *) {
                item.style = .prominent
                item.backgroundTintColor = button.bezelColor
            }
            button.toolTip = "进入纯文字（⇧⌘R），按 Esc 退出。可先选中一段文字。"
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            item.view = button
            item.visibilityPriority = .high
            let menuItem = NSMenuItem(title: "纯文字", action: #selector(toggleReader), keyEquivalent: "")
            menuItem.target = self
            item.menuFormRepresentation = menuItem
            readButton = button
        case .colors:
            configure("纯文字外观与透明度（⌘,）", "paintpalette", #selector(showSettings))
            item.visibilityPriority = .high
        default: return nil
        }
        return item
    }

    func refreshNavigation() {
        previousItem?.isEnabled = web.canGoBack
        nextItem?.isEnabled = web.canGoForward
        let label = web.isLoading ? "停止" : "刷新"
        refreshItem?.image = NSImage(systemSymbolName: web.isLoading ? "xmark" : "arrow.clockwise",
                                     accessibilityDescription: label)
        refreshItem?.toolTip = label
        readButton?.isEnabled = web.url != nil && !extracting
        if address.currentEditor() == nil {
            address.stringValue = displayedURL
        }
        if !reading {
            let title = web.title ?? ""
            window.title = title.isEmpty ? "字窗" : title
        }
    }

    var displayedURL: String {
        guard let url = web.url, !url.isFileURL, url.scheme != "about" else { return "" }
        return url.absoluteString
    }

    @objc func focusLocation() {
        if reading { exitReader() }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(address)
        address.selectText(nil)
    }

    @objc func submitAddress() {
        let input = address.stringValue
        guard let url = Navigation.destination(input) else {
            if input.isEmpty { focusLocation() }
            else { message("无法打开此地址", "请输入网页地址，例如 https://example.com。") }
            return
        }
        window.makeFirstResponder(web)
        address.stringValue = url.absoluteString
        web.load(URLRequest(url: url))
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if command == #selector(NSResponder.cancelOperation(_:)) {
            address.stringValue = displayedURL
            window.makeFirstResponder(web)
            return true
        }
        return false
    }

    @objc func reloadOrStop() {
        guard !reading else { return }
        if web.isLoading { web.stopLoading() }
        else if let failed = failedURL { web.load(URLRequest(url: failed)) }
        else { web.reload() }
    }

    @objc func back() {
        guard web.canGoBack else { return }
        if let session { session.history(back: true) } else { web.goBack() }
    }

    @objc func forward() {
        guard web.canGoForward else { return }
        if let session { session.history(back: false) } else { web.goForward() }
    }

    @objc func home() {
        if reading { exitReader() }
        window.makeFirstResponder(web)
        web.loadFileURL(homeURL, allowingReadAccessTo: homeURL.deletingLastPathComponent())
    }
}
