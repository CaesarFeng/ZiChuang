import AppKit

extension Browser: NSMenuItemValidation {
    func installMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let parent = NSMenuItem()
            parent.title = title
            let menu = NSMenu(title: title)
            parent.submenu = menu
            main.addItem(parent)
            return menu
        }
        @discardableResult
        func add(_ menu: NSMenu, _ label: String, _ action: Selector, _ key: String = "",
                 _ modifiers: NSEvent.ModifierFlags = [.command], system: Bool = false) -> NSMenuItem {
            let item = menu.addItem(withTitle: label, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            if !system { item.target = self }
            return item
        }

        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "字窗阅读"
        let app = submenu(name)
        add(app, "关于" + name, #selector(NSApplication.orderFrontStandardAboutPanel(_:)), system: true)
        app.addItem(.separator())
        add(app, "纯文字外观…", #selector(showSettings), ",")
        app.addItem(.separator())
        add(app, "隐藏或显示字窗", #selector(toggleApplicationVisibility), "h")
        add(app, "退出" + name, #selector(NSApplication.terminate(_:)), "q", system: true)

        let edit = submenu("编辑")
        add(edit, "撤销", Selector(("undo:")), "z", system: true)
        add(edit, "重做", Selector(("redo:")), "z", [.command, .shift], system: true)
        edit.addItem(.separator())
        add(edit, "剪切", #selector(NSText.cut(_:)), "x", system: true)
        add(edit, "复制", #selector(NSText.copy(_:)), "c", system: true)
        add(edit, "粘贴", #selector(NSText.paste(_:)), "v", system: true)
        add(edit, "全选", #selector(NSText.selectAll(_:)), "a", system: true)

        let browse = submenu("浏览")
        add(browse, "输入网址", #selector(focusLocation), "l")
        add(browse, "后退", #selector(back), "[")
        add(browse, "前进", #selector(forward), "]")
        add(browse, "历史记录…", #selector(showHistory), "y")
        add(browse, "刷新或停止", #selector(reloadOrStop), "r")
        add(browse, "示例页", #selector(home), "h", [.command, .shift])

        let read = submenu("阅读")
        let context = NSMenu()
        for m in [read, context] {
            let item = add(m, m === read ? "进入纯文字" : "退出纯文字    Esc", #selector(toggleReader),
                           "r", [.command, .shift])
            if m === read { toggleMenuItem = item }
            add(m, "纯文字外观…", #selector(showSettings), ",")
            let pin = add(m, "纯文字窗口置顶", #selector(togglePinned), "p", [.command, .option])
            pin.state = settings.style.pinned ? .on : .off
            pinMenuItems.append(pin)
            m.addItem(.separator())
            if m === context {
                add(m, "后退", #selector(back), "[")
                add(m, "前进", #selector(forward), "]")
                add(m, "历史记录…", #selector(showHistory), "y")
                m.addItem(.separator())
            }
            add(m, "放大文字", #selector(larger), "=")
            add(m, "缩小文字", #selector(smaller), "-")
            add(m, "默认字号", #selector(resetSize), "0")
            m.addItem(.separator())
            if m === context {
                add(m, "复制", #selector(NSText.copy(_:)), "c", system: true)
                add(m, "全选", #selector(NSText.selectAll(_:)), "a", system: true)
            }
            add(m, "复制全部文字", #selector(copyAll), "c", [.command, .shift])
        }
        reader.text.readingMenu = context

        let win = submenu("窗口")
        add(win, "最小化", #selector(NSWindow.performMiniaturize(_:)), "m", system: true)
        add(win, "关闭窗口", #selector(NSWindow.performClose(_:)), "w", system: true)
        NSApp.mainMenu = main
    }

    @objc func toggleApplicationVisibility() {
        (NSApp.delegate as? Application)?.toggleVisibility()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleApplicationVisibility):
            let global = (NSApp.delegate as? Application)?.hideShortcut.isRegistered == true
            menuItem.title = global ? "全局隐藏或显示字窗" : "隐藏字窗（仅前台）"
            return true
        case #selector(back): return web.canGoBack && session?.isLoading != true
        case #selector(forward): return web.canGoForward && session?.isLoading != true
        case #selector(reloadOrStop): return !reading
        case #selector(copyAll): return reading
        case #selector(toggleReader): return reading || (web.url != nil && !extracting)
        default: return true
        }
    }
}
