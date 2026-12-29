import AppKit

struct Article: Decodable {
    struct Link: Decodable, Equatable {
        let href: String?
        let action: String?
        let direction: String?
        let text: String?
        let start, length: Int?

        var identifier: String? {
            if let href { return href }
            return action.map { "zichuang-turn:" + $0 }
        }
    }

    struct Block: Decodable, Equatable {
        enum Kind: String, Decodable { case title, heading, paragraph, quote, list, code }
        let kind: Kind
        let text: String
        let links: [Link]?
        let anchors: [String]?
    }

    let title: String
    var blocks: [Block]
    let truncated: Bool
    let pager: [Link]?
    let selection: Bool?

    var next: Link? { pager?.first { $0.direction == "next" } }

    static func decode(_ result: Any?) throws -> Article {
        guard let object = result as? [String: Any], JSONSerialization.isValidJSONObject(object)
        else { throw CocoaError(.coderInvalidValue) }
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(Article.self, from: data)
    }

    func attributedText(_ style: ReadingStyle, anchors: inout [String: Int]) -> NSAttributedString {
        let output = NSMutableAttributedString()
        var formats: [Block.Kind: [NSAttributedString.Key: Any]] = [:]
        for (index, block) in blocks.enumerated() {
            let kind = block.kind
            if formats[kind] == nil {
                let p = NSMutableParagraphStyle()
                p.lineSpacing = style.size * 0.38
                p.paragraphSpacing = style.size * (kind == .list ? 0.24 : 0.78)
                p.lineBreakMode = .byWordWrapping
                var font = style.font()
                switch kind {
                case .title:
                    font = style.font(scale: 1.5, bold: true)
                    p.lineSpacing = style.size * 0.2
                case .heading:
                    font = style.font(scale: 1.16, bold: true)
                    p.paragraphSpacingBefore = style.size * 0.4
                case .quote:
                    p.firstLineHeadIndent = style.size
                    p.headIndent = style.size
                case .list:
                    p.headIndent = style.size * 0.85
                case .code:
                    font = NSFont.monospacedSystemFont(ofSize: style.size * 0.88, weight: .regular)
                    p.lineBreakMode = .byCharWrapping
                case .paragraph: break
                }
                formats[kind] = [.paragraphStyle: p, .font: font, .foregroundColor: style.ink.ns]
            }
            let prefix = kind == .list ? "•  " : ""
            let suffix = index + 1 == blocks.count ? "" : "\n"
            let base = output.length + prefix.utf16.count
            for anchor in block.anchors ?? [] { anchors[anchor] = base }
            output.append(NSAttributedString(string: prefix + block.text + suffix, attributes: formats[kind]))
            for link in block.links ?? [] {
                guard let id = link.identifier, let start = link.start, let length = link.length,
                      start >= 0, length > 0, start <= block.text.utf16.count - length else { continue }
                output.addAttribute(.link, value: id, range: NSRange(location: base + start, length: length))
            }
        }
        if let pager, !pager.isEmpty {
            let spacing = NSMutableParagraphStyle()
            spacing.paragraphSpacingBefore = style.size
            spacing.lineSpacing = style.size * 0.45
            spacing.alignment = .center
            let format: [NSAttributedString.Key: Any] = [.font: style.font(scale: 0.91),
                .foregroundColor: style.ink.ns, .paragraphStyle: spacing]
            for (i, link) in pager.enumerated() {
                guard let id = link.identifier, let label = link.text else { continue }
                output.append(NSAttributedString(string: i == 0 ? "\n" : "　　", attributes: format))
                var attrs = format
                attrs[.link] = id
                output.append(NSAttributedString(string: label, attributes: attrs))
            }
        }
        return output
    }
}

final class ReaderView: NSScrollView {
    let text = ReadingTextView(frame: .zero)
    let clip = ReaderClipView(frame: .zero)
    var onApproachEnd: (() -> Void)?
    private var anchors: [String: Int] = [:]
    private(set) var article: Article?
    private var currentStyle: ReadingStyle?
    private var lastSize = NSSize.zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        contentView = clip
        borderType = .noBorder
        drawsBackground = false
        contentView.drawsBackground = false
        automaticallyAdjustsContentInsets = false
        hasHorizontalScroller = false
        hasVerticalScroller = false
        verticalScrollElasticity = .none
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = true
        text.drawsBackground = false
        text.backgroundColor = .clear
        text.focusRingType = .none
        text.isHorizontallyResizable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.containerSize = NSSize(width: frame.width, height: CGFloat.greatestFiniteMagnitude)
        text.setAccessibilityLabel("网页正文")
        documentView = text
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let size = contentSize
        guard size != lastSize, size.width > 0, size.height > 0 else { return }
        lastSize = size
        let margin = min(76, max(14, floor(size.width * 0.068)))
        text.textContainerInset = NSSize(width: margin, height: min(54, max(18, floor(size.width * 0.05))))
        text.minSize = NSSize(width: 0, height: size.height)
        text.setFrameSize(NSSize(width: size.width, height: max(size.height, text.frame.height)))
        text.sizeToFit()
    }

    func load(_ article: Article, style: ReadingStyle) {
        self.article = article
        currentStyle = nil
        apply(style)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        text.scroll(.zero)
    }

    // Replace only the logical end of the stream. Keep both the text selection
    // and the exact vertical offset when new pages arrive below the reader.
    func extend(_ article: Article, style: ReadingStyle) {
        let origin = clip.bounds.origin
        let range = text.selectedRange()
        self.article = article
        currentStyle = nil
        apply(style)
        if NSMaxRange(range) <= text.string.utf16.count { text.setSelectedRange(range) }
        scrollTo(origin.y)
    }

    func apply(_ style: ReadingStyle) {
        guard let article else { return }
        clip.setTransparentHitTesting(style.transparency >= 100)
        text.linkTextAttributes = [.foregroundColor: style.ink.ns, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                   .cursor: NSCursor.pointingHand]
        defer { currentStyle = style }
        if let old = currentStyle, style.size == old.size && style.serif == old.serif {
            if style.ink != old.ink { text.textColor = style.ink.ns }
            return
        }
        let selection = text.selectedRange()
        let keepPosition = currentStyle != nil && contentView.bounds.minY > 0
        let anchor = text.characterIndexForInsertion(at: NSPoint(x: text.textContainerInset.width,
                                                                 y: contentView.bounds.minY + 2))
        anchors.removeAll(keepingCapacity: true)
        text.textStorage?.setAttributedString(article.attributedText(style, anchors: &anchors))
        text.sizeToFit()
        if currentStyle != nil { text.setSelectedRange(selection) }
        if keepPosition, let manager = text.layoutManager, let box = text.textContainer,
           anchor < (text.string as NSString).length {
            let glyph = manager.glyphIndexForCharacter(at: anchor)
            let rect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: box)
            text.scroll(NSPoint(x: 0, y: rect.minY + text.textContainerInset.height))
        }
    }

    @discardableResult
    func jump(to fragment: String) -> Bool {
        guard let offset = anchors[fragment], offset < text.string.utf16.count,
              let manager = text.layoutManager, let box = text.textContainer else { return false }
        let glyph = manager.glyphIndexForCharacter(at: offset)
        let rect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: box)
        scrollTo(rect.minY)
        return true
    }

    var bottom: CGFloat { max(0, text.frame.height - clip.bounds.height) }

    func scrollTo(_ y: CGFloat) {
        clip.scroll(to: NSPoint(x: 0, y: min(bottom, max(0, y))))
        reflectScrolledClipView(clip)
    }

    private var lineHeight: CGFloat { (currentStyle?.size ?? 20) * 1.55 }

    func move(by delta: CGFloat) {
        scrollTo(clip.bounds.minY + delta)
        // Loading only follows intentional downward input, never layout, resize,
        // a style change, or the completion of a previous request.
        if delta > 0 && bottom - clip.bounds.minY < min(420, max(120, clip.bounds.height * 0.55)) {
            onApproachEnd?()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let amount = -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : lineHeight)
        if amount != 0 { move(by: amount) }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let page = max(lineHeight, clip.bounds.height - lineHeight * 1.5)
        switch event.keyCode {
        case 125: move(by: lineHeight)
        case 126: move(by: -lineHeight)
        case 49:  move(by: event.modifierFlags.contains(.shift) ? -page : page)
        case 121: move(by: page)
        case 116: move(by: -page)
        case 115: scrollTo(0)
        case 119: move(by: bottom + 1)
        default: return false
        }
        return true
    }

    func clear() {
        article = nil
        currentStyle = nil
        anchors.removeAll()
        text.string = ""
    }
}
