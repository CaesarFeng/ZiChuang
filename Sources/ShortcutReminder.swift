import AppKit
import SwiftUI

/// An app-local observer. Events always continue to WebKit, the text view
/// and the normal menu key equivalents, even when the panel is visible.
@MainActor
final class ShortcutReminder {
    private weak var owner: NSWindow?
    private var monitor: Any?
    private var pending: Task<Void, Never>?
    private var commandHeld = false
    private lazy var card = ShortcutPanel()
    var panel: NSPanel { card }

    init(owner: NSWindow) {
        self.owner = owner
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown
        ]) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    func stop() {
        reset()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func handle(_ event: NSEvent) {
        if event.type != .flagsChanged {
            if commandHeld && (event.type == .keyDown || !shown || event.window !== panel) {
                dismiss()
            }
            return
        }
        let flags = event.modifierFlags
        guard flags.contains(.command) else { reset(); return }
        // Once another key joins a chord, wait for Command to be released
        // before arming again. Releasing Shift first must not bring up help.
        let firstPress = !commandHeld
        commandHeld = true
        guard flags.intersection([.option, .shift, .control, .function]).isEmpty else {
            dismiss()
            return
        }
        guard firstPress, event.keyCode == 54 || event.keyCode == 55 else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 300_000_000) }
            catch { return }
            guard let self, self.commandHeld, let owner = self.owner, owner.isVisible,
                  !owner.isMiniaturized, owner.attachedSheet == nil else { return }
            self.card.show(near: owner)
            self.shown = true
        }
    }

    private var shown = false
    private func dismiss() {
        pending?.cancel()
        pending = nil
        if shown {
            card.orderOut(nil)
            shown = false
        }
    }

    func reset() {
        commandHeld = false
        dismiss()
    }
}

private final class ShortcutPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "快捷键提醒"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        hidesOnDeactivate = true
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace, .transient, .ignoresCycle]
        isMovableByWindowBackground = true
        let host = NSHostingView(rootView: ShortcutSheet())
        host.sizingOptions = []
        contentView = host
    }

    func show(near window: NSWindow) {
        let area = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let width = min(748, area.width - 24)
        let height = min(668, area.height - 24)
        let frame = NSRect(x: min(max(area.minX + 12, window.frame.midX - width / 2), area.maxX - width - 12),
                           y: min(max(area.minY + 12, window.frame.midY - height / 2), area.maxY - height - 12),
                           width: width, height: height)
        setFrame(frame.integral, display: true)
        orderFront(nil)
    }
}

private struct ShortcutSheet: View {
    private struct Row {
        let title: String
        let keys: [String]
        init(_ title: String, _ keys: String...) {
            self.title = title
            self.keys = keys
        }
    }

    private let reading = [
        Row("切换纯文字模式", "⇧", "⌘", "R"), Row("返回网页", "Esc"),
        Row("向上滚动", "↑"), Row("向下滚动", "↓"),
        Row("向上翻页", "⇧", "空格", "或", "Page Up"), Row("向下翻页", "空格", "或", "Page Down"),
        Row("跳到开头", "Home"), Row("跳到末尾", "End")
    ]
    private let appearance = [
        Row("外观与透明度", "⌘", ","), Row("切换窗口置顶", "⌥", "⌘", "P"),
        Row("放大文字", "⌘", "="), Row("缩小文字", "⌘", "−"),
        Row("恢复默认字号", "⌘", "0"), Row("移动阅读窗口", "⌥", "拖动"),
        Row("最小化", "⌘", "M"), Row("关闭窗口", "⌘", "W")
    ]
    private let browsing = [
        Row("输入网址或搜索", "⌘", "L"), Row("后退", "⌘", "["), Row("前进", "⌘", "]"),
        Row("历史记录", "⌘", "Y"), Row("刷新或停止加载", "⌘", "R"), Row("回到示例页", "⇧", "⌘", "H"),
        Row("全局隐藏或显示字窗", "⌘", "H"), Row("退出应用", "⌘", "Q")
    ]
    private let editing = [
        Row("复制全部正文", "⇧", "⌘", "C"), Row("全选", "⌘", "A"), Row("复制", "⌘", "C"),
        Row("粘贴", "⌘", "V"), Row("剪切", "⌘", "X"), Row("撤销", "⌘", "Z"),
        Row("重做", "⇧", "⌘", "Z")
    ]

    @Environment(\.colorScheme) private var scheme
    private var accent: Color {
        scheme == .dark ? Color(red: 0.43, green: 0.84, blue: 0.78) : Color(red: 0.02, green: 0.40, blue: 0.39)
    }

    private func keycap(_ label: String) -> some View {
        Text(label)
            .font(.system(size: label.count == 1 ? 13 : 11.5, weight: .medium, design: .rounded))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 5)
            .frame(minWidth: 23, minHeight: 21)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
            .shadow(color: Color.black.opacity(0.09), radius: 0, y: 1)
    }

    private func section(_ title: String, _ icon: String, _ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: icon).frame(width: 18)
                Text(title)
            }
            .foregroundStyle(accent).font(.system(size: 14, weight: .semibold))
            .padding(.bottom, 7)
            ForEach(rows, id: \.title) { row in
                HStack(spacing: 4) {
                    Text(row.title).font(.system(size: 13.5)).lineLimit(1)
                    Spacer(minLength: 6)
                    ForEach(row.keys, id: \.self) { key in
                        if key == "或" {
                            Text(key).foregroundStyle(.secondary).font(.caption).padding(.horizontal, 2)
                        } else {
                            keycap(key)
                        }
                    }
                }
                .frame(height: 29)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "keyboard").font(.system(size: 22)).foregroundStyle(accent)
                Text("快捷键提醒").font(.system(size: 20, weight: .semibold))
                Spacer()
                Text("松开").foregroundStyle(.secondary)
                keycap("⌘")
                Text("收起").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 26).frame(height: 64)
            Divider()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 19) {
                        section("纯文字阅读", "book", reading)
                        section("网页与应用", "globe", browsing)
                    }
                    Divider()
                    VStack(spacing: 19) {
                        section("外观与窗口", "paintpalette", appearance)
                        section("文字编辑", "scissors", editing)
                    }
                }
                .padding(.horizontal, 26).padding(.vertical, 18)
            }
            Divider()
            HStack(spacing: 16) {
                Text("⌘  Command")
                Text("⌥  Option")
                Text("⇧  Shift")
                Spacer()
                Text("Fn + ↑ ↓ 翻页　Fn + ← → 到开头或末尾")
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 26).frame(height: 43)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.13), lineWidth: 1))
    }
}
