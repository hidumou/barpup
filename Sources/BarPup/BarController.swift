import AppKit

struct BarEntry: Identifiable {
    let id: UInt32
    let name: String
    var icon: NSImage
    let protected: Bool
    let frame: CGRect  // Top-left points local to this map’s display.
    let pid: pid_t
    // The same status item has a different window on each display.
    var primaryWindow: UInt32? = nil
    var background: NSImage? = nil
    var storageIdentity: Identity { Identity(window: primaryWindow ?? id, pid: pid) }

    struct Identity: Hashable {
        let window: UInt32
        let pid: pid_t
    }
    var identity: Identity { Identity(window: id, pid: pid) }
}

struct BarMap {
    let control: CGRect
    let entries: [BarEntry]
}

// Keep the geometric rules independent of WindowServer for repeatable tests.
// Quartz uses a top-left origin and may list a separate copy on each screen.
enum BarLayout {
    static func isItem(_ frame: CGRect, in screen: CGRect, height: CGFloat) -> Bool {
        abs(frame.minY - screen.minY) <= 1 && abs(frame.height - height) <= 1 &&
        frame.width >= 4 && frame.width < screen.width / 2 &&
        frame.minX >= screen.minX && frame.maxX <= screen.maxX
    }

    // A fullscreen row can retreat exactly one height above its display
    // during a run. This transform is only for validating known identities.
    static func parkedFrame(_ frame: CGRect, in screen: CGRect) -> CGRect? {
        let projected = frame.offsetBy(dx:0,dy:frame.height)
        guard (16...64).contains(frame.height), abs(frame.maxY-screen.minY) <= 0.5,
              isItem(projected,in:screen,height:frame.height) else { return nil }
        return projected
    }

    static func protected(bundle: String?, name: String) -> Bool {
        guard let bundle, !bundle.isEmpty, !name.isEmpty else { return true }
        return bundle == "io.github.hidumou.BarPup" ||
            bundle.lowercased().hasPrefix("com.apple.") ||
            bundle.localizedCaseInsensitiveContains("surge") ||
            name.localizedCaseInsensitiveContains("surge")
    }

    // Match a display copy only at the same offset from the right edge.
    // An app can own several identically sized items.
    static func primaryWindow(for frame: CGRect, pid: pid_t, display: CGRect, primary: CGRect,
                              candidates: [(id: UInt32, pid: pid_t, frame: CGRect)],
                              hiddenFallback: Bool = false, excluding copyID: UInt32? = nil) -> UInt32? {
        let offset = display.maxX - frame.maxX
        let matches = candidates.filter { item in
            let f = item.frame
            guard item.id != copyID, item.pid == pid, f.width == frame.width,
                  abs(primary.maxX - f.maxX - offset) <= 0.5 else { return false }
            if !hiddenFallback { return isItem(f,in:primary,height:f.height) }
            // A fullscreen app can park the entire primary menu row one
            // height above its display.
            return f.height == frame.height && f.minX >= primary.minX && f.maxX <= primary.maxX &&
                (abs(f.minY-primary.minY) <= 0.5 || abs(f.maxY-primary.minY) <= 0.5)
        }
        return matches.count == 1 ? matches.first?.id : nil
    }
}

extension BarMap {
    // A reused number, duplicate copy or newly overlapping neighbour cannot
    // inherit a cover. Verify against the full row, including hidden items.
    func slot(for key: BarEntry.Identity) -> BarEntry? {
        let matches = entries.filter { $0.storageIdentity == key }
        guard matches.count == 1, let item = matches.first, !item.protected,
              (18...68).contains(item.frame.width), item.frame.minY >= 0,
              item.frame.maxY <= control.maxY, !item.frame.intersects(control),
              !entries.contains(where:{ $0.identity != item.identity && $0.frame.intersects(item.frame) })
        else { return nil }
        return item
    }

    func accepts(_ chosen: [BarEntry], excluding hidden: Set<BarEntry.Identity>) -> Bool {
        var seen = hidden
        return !chosen.isEmpty && chosen.allSatisfy { entry in
            guard !entry.protected, seen.insert(entry.storageIdentity).inserted,
                  let live = slot(for:entry.storageIdentity) else { return false }
            return live.identity == entry.identity && live.frame == entry.frame
        }
    }

    func excluding(_ hidden: Set<BarEntry.Identity>) -> BarMap {
        // Validate overlap before filtering, so hiding one item never makes
        // its neighbour eligible through an ambiguous frame.
        BarMap(control:control,entries:entries.filter { item in
            !hidden.contains(item.storageIdentity) && !entries.contains {
                hidden.contains($0.storageIdentity) && $0.frame.intersects(item.frame)
            }
        })
    }
}

// Keep the interaction controller independently testable without issuing system events.
@MainActor
protocol StatusBackend: AnyObject {
    var busy: Bool { get }
    var collapsed: Bool { get }
    func destination(for identity: BarEntry.Identity, on screen: NSScreen?) -> CGRect?
    func hide(_ entries: [BarEntry], on screen: NSScreen?, completion: @escaping (String?) -> Void)
    func playMap(on screen: NSScreen?) -> BarMap?
    func handoffMap(on screen: NSScreen?) -> BarMap?
    func tuckedItems() -> [BarEntry]
    func expandAll(completion: @escaping (String?) -> Void)
    func restore(_ identity: BarEntry.Identity, completion: @escaping (String?) -> Void)
    func cancelPending()
    func setKennelOpen(_ open: Bool)
    func popUp(_ menu: NSMenu)
}

@MainActor
final class BarController: NSObject, StatusBackend {
    private let toggleButton: NSStatusItem
    private let toggleAction: () -> Void
    private let showAction: () -> Void
    private var kennelOpen = false
    private let idleImage = HoundArt.statusIcon()
    private let openImage = HoundArt.openHouseIcon()
    private var loadedImage: NSImage?
    private var stored: [BarEntry] = []
    private var hidden: Set<BarEntry.Identity> { Set(stored.map(\.identity)) }
    private let covers = SlotCovers()
    private var monitor: Timer?
    private var lastWindows: [Window] = []
    private var stopped = false
    var hasShortcut = false { didSet { updateLabel() } }
    var collapsed: Bool { !stored.isEmpty }
    var busy: Bool { false }  // Local handoffs are synchronous.
    var onChange: (() -> Void)?
    var capture: Desktop.Capture = MenuBarCapture.read

    private let testMode = CommandLine.arguments.contains("--smoke-test")
    private let tearTest = CommandLine.arguments.contains("--relay-test")
    var fixtureProcess: Process?
    private var fixturePID: pid_t? {
        guard testMode || tearTest, let process = fixtureProcess, process.isRunning,
              process.executableURL == Bundle.main.executableURL else { return nil }
        return process.processIdentifier
    }

    init(toggle: @escaping () -> Void, show: @escaping () -> Void) {
        toggleAction = toggle
        showAction = show
        let switchName = testMode || tearTest ? "BarPupTestSwitch" : "BarPupSwitch"
        let key = "NSStatusItem Preferred Position " + switchName
        if UserDefaults.standard.object(forKey:key) == nil {
            UserDefaults.standard.set(0,forKey:key)
        }
        toggleButton = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        toggleButton.autosaveName = NSStatusItem.AutosaveName(switchName)
        toggleButton.isVisible = true
        super.init()
        if let button = toggleButton.button {
            button.image = idleImage
            button.target = self
            button.action = #selector(pressed(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateLabel()
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self,selector:#selector(refreshBackground),name:name,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(refreshBackground),
            name:NSColor.systemColorsDidChangeNotification,object:nil)
        workspace.addObserver(self,selector:#selector(appExited(_:)),
            name:NSWorkspace.didTerminateApplicationNotification,object:nil)
    }

    @objc private func pressed(_ sender: Any) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showAction()
        } else {
            toggleAction()
        }
    }

    func popUp(_ menu: NSMenu) {
        guard let button = toggleButton.button else { return }
        toggleButton.menu = menu
        defer { toggleButton.menu = nil }
        button.performClick(nil)
    }

    func setKennelOpen(_ open: Bool) {
        guard kennelOpen != open else { return }
        kennelOpen = open
        updateButton()
    }

    private func updateButton() {
        toggleButton.button?.image = kennelOpen ? openImage : (loadedImage ?? idleImage)
        updateLabel()
    }

    private func updateLabel() {
        if kennelOpen {
            toggleButton.button?.setAccessibilityLabel("召回小狗，Esc")
            return
        }
        let play = (hasShortcut ? "点击晃动的图标收纳 ⌃⇧B" : "点击晃动的图标收纳") +
            (CGPreflightScreenCaptureAccess() ? "" : " · 原图需屏幕录制")
        let label = loadedImage != nil ? "送回收纳的图标" : play
        toggleButton.button?.setAccessibilityLabel("BarPup，\(label)")
    }

    func cancelPending() {}  // A session cancellation never discards prior selections.

    @objc private func displaysChanged() {
        onChange?()
        refreshBackground()
    }

    @objc private func refreshBackground() {
        guard collapsed else { return }
        synchronize(force:true,refresh:true)
    }

    @objc private func appExited(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              stored.contains(where:{ $0.pid == app.processIdentifier }) else { return }
        stored.removeAll { $0.pid == app.processIdentifier }
        selectionChanged()
    }

    func shutdown() {
        stopped = true
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stored.removeAll()
        selectionChanged()
    }

    private struct Window: Equatable {
        let id: UInt32
        let pid: pid_t
        let bounds: CGRect
        let visible: Bool
    }

    private func windows() -> [Window] {
        guard let records = CGWindowListCopyWindowInfo(.optionAll, 0) as? [[String: Any]] else { return [] }
        let layer = CGWindowLevelForKey(.statusWindow)
        return records.compactMap { row in
            guard row[kCGWindowLayer as String] as? Int32 == layer,
                  let id = row[kCGWindowNumber as String] as? UInt32,
                  let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                  let rect = row[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: rect as CFDictionary) else { return nil }
            return Window(id: id, pid: pid, bounds: frame,
                          visible: row[kCGWindowIsOnscreen as String] as? Bool == true)
        }
    }

    private var switchID: UInt32? { toggleButton.button?.window.map { UInt32($0.windowNumber) } }

    func rawMap(on screen: NSScreen?) -> BarMap? {
        guard !stopped, let screen = screen ?? NSScreen.screens.first else { return nil }
        return rawMap(on:screen,records:windows())
    }

    private func rawMap(on display: NSScreen, records: [Window]) -> BarMap? {
        let screen = CGDisplayBounds(display.barDisplayID)
        let secondary = display.barDisplayID != CGMainDisplayID()
        func local(_ frame: CGRect) -> CGRect { frame.offsetBy(dx:-screen.minX,dy:-screen.minY) }
        let own = records.filter {
            $0.pid == getpid() && $0.visible && BarLayout.isItem($0.bounds,in:screen,height:$0.bounds.height)
        }
        let buttonID: UInt32?
        if secondary {
            let width = toggleButton.button?.window?.frame.width ?? 0
            buttonID = own.min { abs($0.bounds.width-width) < abs($1.bounds.width-width) }?.id
        } else {
            buttonID = switchID
        }
        guard let control = own.first(where: { $0.id == buttonID })?.bounds else { return nil }
        let placeholder = NSImage()
        let primary = CGDisplayBounds(CGMainDisplayID())
        let originals = secondary ? records.filter(\.visible).map { (id:$0.id,pid:$0.pid,frame:$0.bounds) } : []
        let allRows = secondary ? records.map { (id:$0.id,pid:$0.pid,frame:$0.bounds) } : []
        let entries: [BarEntry] = records.compactMap { w in
            guard w.visible, w.id != buttonID,
                  BarLayout.isItem(w.bounds, in: screen, height: control.height) else { return nil }
            let isOwn = w.pid == getpid() || w.pid == fixturePID
            guard !isOwn || testMode || tearTest else { return nil }
            let app = NSRunningApplication(processIdentifier: w.pid)
            let name = isOwn ? "BarPupTestItem" : app?.localizedName ?? "未知项目"
            let protected = !isOwn && (testMode || tearTest ||
                app?.bundleURL == nil || app?.localizedName == nil ||
                BarLayout.protected(bundle: app?.bundleIdentifier, name: name))
            let original: UInt32? = secondary
                ? BarLayout.primaryWindow(for:w.bounds,pid:w.pid,display:screen,primary:primary,
                                          candidates:originals,excluding:w.id)
                  ?? BarLayout.primaryWindow(for:w.bounds,pid:w.pid,display:screen,primary:primary,
                                             candidates:allRows,hiddenFallback:true,excluding:w.id)
                : nil
            return BarEntry(id: w.id, name: name, icon: placeholder, protected: protected || (secondary && original == nil),
                            frame: local(w.bounds), pid: w.pid, primaryWindow:original)
        }
        return BarMap(control:local(control),entries:entries.sorted { $0.frame.midX < $1.frame.midX })
    }

    // Never expose a parked row to hit testing. The control and every
    // selected window must still be identifiable at the same offset.
    private func parkedMap(on screen: NSScreen, records: [Window]) -> BarMap? {
        let bounds = CGDisplayBounds(screen.barDisplayID)
        let parked = records.map { w -> Window in
            guard !w.visible, let frame = BarLayout.parkedFrame(w.bounds,in:bounds) else { return w }
            return Window(id:w.id,pid:w.pid,bounds:frame,visible:true)
        }
        return rawMap(on:screen,records:parked)
    }

    func handoffMap(on screen: NSScreen?) -> BarMap? {
        guard let screen, !stopped else { return nil }
        let records = windows()
        return (rawMap(on:screen,records:records) ?? parkedMap(on:screen,records:records))?.excluding(hidden)
    }

    func playMap(on screen: NSScreen?) -> BarMap? {
        rawMap(on:screen)?.excluding(hidden)
    }

    func destination(for identity: BarEntry.Identity, on screen: NSScreen?) -> CGRect? {
        guard hidden.contains(identity) else { return nil }
        return rawMap(on:screen)?.slot(for:identity)?.frame
    }

    func tuckedItems() -> [BarEntry] { stored }

    func hide(_ entries: [BarEntry], on screen: NSScreen?, completion: @escaping (String?) -> Void) {
        guard let screen, !stopped else { completion("屏幕已改变"); return }
        let records = windows()
        let visible = rawMap(on:screen,records:records)
        guard let row = visible ?? parkedMap(on:screen,records:records), row.accepts(entries,excluding:hidden),
              entries.allSatisfy({ $0.background?.size == $0.frame.size }) else {
            completion("图标位置或背景变了，未收纳")
            return
        }
        // Order the real-size covers under the animation before releasing
        // its last frame. Only the owning application can remove a status item.
        for entry in entries {
            covers.install(entry,on:screen,show:visible != nil)
            let key = entry.storageIdentity
            stored.insert(BarEntry(id:key.window,name:entry.name,icon:entry.icon,protected:false,
                                   frame:entry.frame,pid:key.pid),at:0)
        }
        selectionChanged()
        completion(nil)
    }

    func restore(_ identity: BarEntry.Identity, completion: @escaping (String?) -> Void) {
        guard let index = stored.firstIndex(where:{ $0.identity == identity }) else {
            completion("找不到原来的图标")
            return
        }
        stored.remove(at:index)
        selectionChanged()
        completion(nil)
    }

    func expandAll(completion: @escaping (String?) -> Void) {
        stored.removeAll()
        selectionChanged()
        completion(nil)
    }

    private func selectionChanged() {
        loadedImage = stored.first.map { HoundArt.loadedHouseIcon($0.icon) }
        updateButton()
        covers.discard(except:hidden)
        if stored.isEmpty {
            monitor?.invalidate()
            monitor = nil
            lastWindows = []
            return
        }
        if monitor == nil {
            // Metadata only. No frame capture loop or global input monitor.
            let timer = Timer(timeInterval:0.16,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated { self?.synchronize() }
            }
            timer.tolerance = 0.025
            monitor = timer
            RunLoop.main.add(timer,forMode:.common)
        }
        synchronize(force:true)
    }

    private func synchronize(force: Bool = false, refresh: Bool = false) {
        guard collapsed, !stopped else { return }
        let records = windows()
        guard !records.isEmpty else {
            covers.discard(except:[])
            lastWindows = []
            return
        }
        guard force || lastWindows != records else { return }
        lastWindows = records
        // Offscreen windows still exist in optionAll while a fullscreen row
        // is parked. Retire only identities actually removed from the server.
        let live = Set(records.map { BarEntry.Identity(window:$0.id,pid:$0.pid) })
        if !hidden.isSubset(of:live) {
            stored.removeAll { !live.contains($0.identity) }
            selectionChanged()
            return
        }
        let rows = NSScreen.screens.map { ($0,rawMap(on:$0,records:records)) }
        covers.sync(rows,hidden:hidden,refresh:refresh,capture:capture,failed:{ [weak self] missing in
            guard let self else { return }
            self.stored.removeAll { missing.contains($0.identity) }
            self.selectionChanged()
        }) { [weak self] screen in
            self?.rawMap(on:screen)
        }
    }
}

extension NSScreen {
    var barDisplayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
    }
}
