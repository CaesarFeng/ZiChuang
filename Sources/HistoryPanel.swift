import AppKit
import Combine

extension Browser {
    @objc func showHistory() {
        historyPanel.show(near: window)
    }

    func openVisit(_ visit: Visit) {
        guard Navigation.isWebURL(visit.url), history.visits.contains(where: { $0.id == visit.id }) else { return }
        historyPanel.close()
        if reading { exitReader() }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
        web.load(URLRequest(url: visit.url))
    }
}

@MainActor
final class HistoryPanel: NSPanel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let history: BrowsingHistory
    private let open: (Visit) -> Void
    private var observation: AnyCancellable?
    private var results = [Visit]()
    let search = NSSearchField()
    let table = NSTableView()
    private let status = NSTextField(labelWithString: "")
    private let empty = NSTextField(labelWithString: "")
    private let clear = NSButton(title: "清空历史记录…", target: nil, action: #selector(confirmClear))

    init(history: BrowsingHistory, open: @escaping (Visit) -> Void) {
        self.history = history
        self.open = open
        super.init(contentRect: NSRect(x: 0, y: 0, width: 580, height: 490),
                   styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        title = "历史记录"
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = true
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        contentMinSize = NSSize(width: 390, height: 240)
        search.placeholderString = "搜索标题或网址"
        search.setAccessibilityLabel("搜索历史记录")
        search.controlSize = .large
        search.delegate = self
        initialFirstResponder = search

        let column = NSTableColumn(identifier: .init("visit"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 54
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickRow)
        table.setAccessibilityLabel("最近访问的网页")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        scroll.borderType = .bezelBorder
        scroll.automaticallyAdjustsContentInsets = false
        empty.textColor = .secondaryLabelColor
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 12)
        status.lineBreakMode = .byTruncatingTail
        clear.target = self
        clear.setContentCompressionResistancePriority(.required, for: .horizontal)

        let root = contentView!
        for view in [search, scroll, status, clear, empty] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            search.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            search.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: -1),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: 1),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            clear.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 13),
            clear.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            clear.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -13),
            status.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            status.centerYAnchor.constraint(equalTo: clear.centerYAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: clear.leadingAnchor, constant: -8)
        ])
        observation = history.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            if let self, self.isVisible { self.refresh() }
        }
    }

    func show(near owner: NSWindow) {
        if !isVisible {
            let bounds = owner.screen?.visibleFrame ?? owner.frame
            let x = min(owner.frame.midX - frame.width / 2, bounds.maxX - frame.width)
            let y = min(owner.frame.midY - frame.height / 2, bounds.maxY - frame.height)
            setFrameOrigin(NSPoint(x: max(x, bounds.minX), y: max(y, bounds.minY)))
            search.stringValue = ""
            refresh(reset: true)
        }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(search)
        search.selectText(nil)
    }

    override func cancelOperation(_ sender: Any?) { close() }

    private func refresh(reset: Bool = false) {
        results = history.matching(search.stringValue)
        table.reloadData()
        if reset {
            table.deselectAll(nil)
            if !results.isEmpty { table.scrollRowToVisible(0) }
        }
        empty.stringValue = history.visits.isEmpty ? "暂无历史记录" : "没有匹配的历史记录"
        empty.isHidden = !results.isEmpty
        clear.isEnabled = !history.visits.isEmpty
        status.stringValue = history.storageError ?? "共 \(results.count) 条 · 仅保存在本机"
        status.textColor = history.storageError == nil ? .secondaryLabelColor : .systemRed
    }

    func controlTextDidChange(_ obj: Notification) { refresh(reset: true) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)): close()
        case #selector(NSResponder.insertNewline(_:)):
            if !results.isEmpty { open(results[max(0, table.selectedRow)]) }
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            guard !results.isEmpty else { return true }
            let step = command == #selector(NSResponder.moveDown(_:)) ? 1 : -1
            let index = min(max(0, table.selectedRow + step), results.count - 1)
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        default: return false
        }
        return true
    }

    @objc private func clickRow() {
        if results.indices.contains(table.clickedRow) { open(results[table.clickedRow]) }
    }

    @objc private func removeRow(_ sender: NSButton) {
        let index = table.row(for: sender)
        if results.indices.contains(index) { history.remove(results[index]) }
    }

    @objc func confirmClear() {
        let alert = NSAlert()
        alert.messageText = "清空全部历史记录？"
        alert.informativeText = "将删除字窗在这台 Mac 上保存的全部浏览记录。此操作无法撤销。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "全部清空").hasDestructiveAction = true
        alert.beginSheetModal(for: self) { [weak self] response in
            if response == .alertSecondButtonReturn { self?.history.clear() }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let key = NSUserInterfaceItemIdentifier("HistoryRow")
        let cell = tableView.makeView(withIdentifier: key, owner: self) as? HistoryRow ?? HistoryRow()
        cell.identifier = key
        cell.remove.target = self
        cell.remove.action = #selector(removeRow(_:))
        cell.display(results[row])
        return cell
    }
}

private final class HistoryRow: NSTableCellView {
    private let name = NSTextField(labelWithString: "")
    private let address = NSTextField(labelWithString: "")
    private let time = NSTextField(labelWithString: "")
    let remove = NSButton(image: NSImage(systemSymbolName: "trash", accessibilityDescription: "删除这条记录")!,
                          target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        name.font = .systemFont(ofSize: 14, weight: .medium)
        address.font = .systemFont(ofSize: 12)
        address.textColor = .secondaryLabelColor
        for label in [name, address] {
            label.lineBreakMode = .byTruncatingTail
            label.usesSingleLineMode = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        time.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        time.textColor = .secondaryLabelColor
        time.alignment = .right
        remove.isBordered = false
        remove.contentTintColor = .secondaryLabelColor
        remove.toolTip = "删除这条记录"
        for view in [name, address, time, remove] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            name.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -1),
            name.trailingAnchor.constraint(equalTo: time.leadingAnchor, constant: -12),
            address.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            address.trailingAnchor.constraint(equalTo: name.trailingAnchor),
            address.topAnchor.constraint(equalTo: centerYAnchor, constant: 3),
            time.centerYAnchor.constraint(equalTo: centerYAnchor),
            time.trailingAnchor.constraint(equalTo: remove.leadingAnchor, constant: -14),
            remove.centerYAnchor.constraint(equalTo: centerYAnchor),
            remove.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            remove.widthAnchor.constraint(equalToConstant: 26),
            remove.heightAnchor.constraint(equalToConstant: 26)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func display(_ visit: Visit) {
        name.stringValue = visit.title
        address.stringValue = visit.url.absoluteString
        toolTip = visit.title + "\n" + address.stringValue
        remove.setAccessibilityLabel("删除记录 " + visit.title)
        let date = visit.visitedAt
        let calendar = Calendar.current
        let day = calendar.isDateInToday(date) ? "今天" : calendar.isDateInYesterday(date) ? "昨天" :
            date.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
        time.stringValue = day + "\n" + date.formatted(.dateTime.hour().minute())
    }
}
