import AppKit

@MainActor
private final class MenuProbe: NSObject {
    private weak var opened: NSMenu?
    private(set) var closed = false

    @objc func track(_ note: Notification) {
        guard let menu = note.object as? NSMenu else { return }
        if note.name == NSMenu.didBeginTrackingNotification {
            opened = menu
            menu.perform(#selector(NSMenu.cancelTracking),with:nil,afterDelay:0.07,inModes:[.eventTracking,.common])
        } else if menu === opened {
            closed = !menu.items.isEmpty
        }
    }
}

extension AppDelegate {
    // Only the temporary item participates. The smoke check needs neither
    // screen capture nor a simulated click, even when no permission is granted.
    func smokeTest() async {
        guard testing else { exit(1) }
        let d = desktop!
        d.capture = nil
        let secondary = CommandLine.arguments.contains("--secondary")
        guard !secondary || NSScreen.screens.count > 1,
              let screen = secondary ? NSScreen.screens.last : NSScreen.screens.first else {
            print("FAIL requested display is unavailable")
            exit(1)
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let sample = NSStatusBar.system.statusItem(withLength:34)
        sample.button?.title = "●"
        var failures = 0
        func check(_ ok: Bool, _ title: String) {
            print(ok ? "PASS" : "FAIL",title)
            if !ok { failures += 1 }
        }
        func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds:ms*1_000_000) }
        func slot() -> BarEntry? {
            guard let window = sample.button?.window else { return nil }
            return bar.rawMap(on:screen)?.entries.first {
                $0.pid == getpid() && Int($0.storageIdentity.window) == window.windowNumber
            }
        }
        func released() -> Bool {
            guard let item = slot() else { return false }
            let point = CGPoint(x:screen.frame.minX+item.frame.midX,y:screen.frame.maxY-item.frame.midY)
            return d.mode == .idle && d.trail.surface == nil && !d.returnPicker.isVisible &&
                d.buttons.frames.isEmpty && !d.buttons.isTracking && !bar.busy && !bar.collapsed &&
                NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0) == Int(item.id)
        }

        await wait(600)
        check(released(),"idle leaves the test status window reachable")
        d.startRelay(at:.zero)
        d.step(Signal(point:.zero))
        let surface = d.trail.surface
        let marks = d.relay?.board.stations ?? []
        check(d.mode == .relay && d.relay?.waiting == true && marks.count == 1 &&
              marks.first?.id == slot()?.identity && d.playScreen == screen &&
              d.buttons.frames == marks.map(\.frame),"only the temporary icon is armed")
        check(surface?.canBecomeKey == false && surface?.canBecomeMain == false &&
              surface?.ignoresMouseEvents == true && surface?.isOpaque == false && surface?.hasShadow == false &&
              d.trail.hitTest(.zero) == nil,"effect surface is nonactivating and click-through")
        check(surface?.frame.maxY == d.mainFrame.maxY && surface?.frame.height == d.barHeight &&
              (surface?.level.rawValue ?? 0) > NSWindow.Level.statusBar.rawValue,"effect stays inside the menu bar")
        d.step(Signal(point:.zero,escape:true))
        check(d.buttons.frames.isEmpty && (d.reduced || d.relay?.recall != nil),
              "Escape releases input while the dog goes home")
        let deadline = d.now+3
        while d.mode == .relay && d.now < deadline {
            await wait(16)
            d.step(Signal(point:.zero))
        }
        check(released() && surface?.isVisible == false,"return home leaves no background hit regions")

        d.startRelay(at:.zero)
        d.step(Signal(point:.zero))
        d.layoutChanged()
        await wait(80)
        check(released(),"layout changes clear the active layer and restore hit testing")

        let probe = MenuProbe()
        for name in [NSMenu.didBeginTrackingNotification,NSMenu.didEndTrackingNotification] {
            NotificationCenter.default.addObserver(probe,selector:#selector(MenuProbe.track(_:)),name:name,object:nil)
        }
        d.contextMenu()
        await wait(200)
        NotificationCenter.default.removeObserver(probe)
        check(probe.closed && released(),"native status menu opens and closes")
        check(NSApp.keyWindow == nil && NSApp.mainWindow == nil &&
              NSWorkspace.shared.frontmostApplication?.processIdentifier == front,"desktop focus is preserved")
        d.stop()
        NSStatusBar.system.removeStatusItem(sample)
        bar.shutdown()
        print("Desktop smoke failures:",failures)
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
