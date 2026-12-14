import AppKit

extension Desktop {
    @objc func expandAll() {
        guard !bar.busy, bar.collapsed else { return }
        stop()
        let epoch = generation
        bar.expandAll { [weak self] error in
            guard let self, self.generation == epoch else { return }
            if let error { self.missRelay(error); return }
            self.coats.removeAll()
            self.play("Pop")
        }
    }

    func contextMenu() {
        guard !bar.busy else { return }
        if mode == .relay { cancelRelay(); return }
        stop()
        let menu = NSMenu()
        @discardableResult
        func add(_ title: String, _ action: Selector, checked: Bool = false) -> NSMenuItem {
            let item = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            item.target = self
            item.state = checked ? .on : .off
            return item
        }
        let collect = add("收纳图标",#selector(beginRelay))
        if hasShortcut {
            collect.keyEquivalent = "b"
            collect.keyEquivalentModifierMask = [.control,.shift]
        }
        if bar.collapsed { add("全部展开",#selector(expandAll)) }
        if capture != nil && !CGPreflightScreenCaptureAccess() {
            add("允许读取菜单栏原图…",#selector(artworkSettings))
        }
        menu.addItem(.separator())
        add("减少动态效果",#selector(motionMenu),checked:reduced)
        add("音效",#selector(soundMenu),checked:UserDefaults.standard.bool(forKey:"sound"))
        menu.addItem(.separator())
        add("退出 BarPup",#selector(quitMenu))
        bar.popUp(menu)
    }

    @objc private func artworkSettings() {
        requestArtwork()
        if !CGPreflightScreenCaptureAccess(),
           let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestArtwork() {
        guard !testing, !CGPreflightScreenCaptureAccess() else { return }
        _ = CGRequestScreenCaptureAccess()
    }
    @objc private func motionMenu() {
        UserDefaults.standard.set(!reduced,forKey:"reduced")
    }
    @objc private func soundMenu() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey:"sound"),forKey:"sound")
        play("Pop")
    }
    @objc private func quitMenu() { NSApp.terminate(nil) }
}
