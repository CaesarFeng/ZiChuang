import AppKit

final class ReaderClipView: NSClipView {
    private(set) var hasHitSurface = false

    func setTransparentHitTesting(_ enabled: Bool) {
        guard enabled != hasHitSurface else { return }
        hasHitSurface = enabled
        needsDisplay = true
    }

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard hasHitSurface else { return }
        // WindowServer passes clicks through pixels with zero alpha. One neutral
        // alpha step covers the entire viewport, including gaps between glyphs.
        NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1.0 / 255).setFill()
        dirtyRect.fill(using: .copy)
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

final class ReadingTextView: NSTextView {
    var readingMenu: NSMenu?
    var onLink: ((String) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? { readingMenu }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func clicked(onLink link: Any, at charIndex: Int) {
        if let url = link as? URL { onLink?(url.absoluteString) }
        else if let value = link as? String { onLink?(value) }
        // Do not forward links to AppKit's system-wide URL handler.
    }

    func shouldDrag(at point: NSPoint) -> Bool {
        guard let manager = layoutManager, let box = textContainer,
              let storage = textStorage, storage.length > 0 else { return true }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        guard p.x >= 0, p.y >= 0, p.x < box.size.width else { return true }
        // The nearest glyph can be on a completely different line. Check its
        // actual line bounds before letting NSTextView begin a selection.
        let glyph = manager.glyphIndex(for: p, in: box)
        guard glyph < manager.numberOfGlyphs,
              manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil).contains(p)
        else { return true }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return true }
        if let font = storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont {
            let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = line.minY + manager.location(forGlyphAt: glyph).y
            if p.y < baseline - font.ascender || p.y > baseline - font.descender { return true }
        }
        if storage.attribute(.link, at: index, effectiveRange: nil) != nil { return false }
        let codeUnit = (storage.string as NSString).character(at: index)
        guard let scalar = UnicodeScalar(codeUnit) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.option) || shouldDrag(at: point) {
            window?.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}
