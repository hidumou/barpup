import AppKit

enum Mode { case idle, relay }

struct Signal {
    let point: CGPoint
    var interrupt = false
    var escape = false
}

struct Miss {
    let reason: String
    let start: Double
}

@MainActor
final class Desktop: NSObject {
    let bar: StatusBackend
    let uptime: () -> Double
    let testing: Bool
    lazy var trail = Trail(desktop:self)
    var mode = Mode.idle
    var hasShortcut = false
    var playedRips: Set<BarEntry.Identity> = []
    var barkIndex = -1
    let voice = PuppyVoice()
    lazy var buttons = PlayButtons(
        onDown:{ [weak self] in self?.playInput(.down,at:$0) },
        onDrag:{ [weak self] in self?.playInput(.drag,at:$0) },
        onUp:{ [weak self] in self?.playInput(.up,at:$0) },
        onCancel:{ [weak self] in self?.cancelRelay() }
    )
    // The chooser owns mouse tracking for the entire session. Each successful
    // release hands its dog to runners and leaves the remaining slots armed.
    var chooser: Relay?
    var runners: [Relay] = []
    var relay: Relay? { runners.first ?? chooser }
    var targets: [Target] { runners.compactMap { $0.round?.target } }
    var assigned: Set<BarEntry.Identity> { Set(targets.map(\.mark.id)) }
    var rowParked = false
    let returnPicker = ReturnPicker()
    var delivery: ReturnJourney?
    var coats: [BarEntry.Identity:Int] = [:]
    typealias Capture = @MainActor ([BarRegion],CGWindowID?) async -> TransferImages?
    var capture: Capture?
    var captureStarted = 0.0
    var captureTask: Task<Void,Never>?
    var transfer: TransferImages?
    var storing: BarEntry.Identity?
    var playScreen: NSScreen?
    var layout: BarMap?
    var miss: Miss?
    var activity = 0.0
    var changedAt = 0.0
    var timer: Timer?
    var lastScan = -Double.infinity
    var lastSignal = Signal(point:.zero)
    var generation = 0
    var previousCount: UInt32 = 0
    var forceReduced = false
    var reduced: Bool {
        forceReduced || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ||
            UserDefaults.standard.bool(forKey:"reduced")
    }
    var now: Double { uptime() }
    var mainFrame: CGRect { playScreen?.frame ?? NSScreen.screens.first?.frame ?? CGDisplayBounds(CGMainDisplayID()) }
    var anchor: CGPoint {
        layout?.control.center ?? CGPoint(x:mainFrame.width-120,y:barHeight/2)
    }
    var barHeight: CGFloat { layout?.control.maxY ?? NSStatusBar.system.thickness }

    init(bar: StatusBackend, testing: Bool, uptime: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.uptime = uptime
        self.bar = bar
        self.testing = testing
        super.init()
    }

    var pointer: CGPoint {
        let p = NSEvent.mouseLocation
        return CGPoint(x:p.x-mainFrame.minX,y:mainFrame.maxY-p.y)
    }

    func toggle() {
        guard !bar.busy else { return }
        if mode == .relay { cancelRelay() }
        else if bar.collapsed { retrieve() }
        else { startRelay() }
    }

    private func screenForPlay() -> NSScreen? {
        if testing {
            return CommandLine.arguments.contains("--secondary") ? NSScreen.screens.last : NSScreen.screens.first
        }
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { screen in
            let f = screen.frame
            return location.x >= f.minX && location.x < f.maxX && location.y > f.minY && location.y <= f.maxY
        } ?? NSScreen.screens.first
    }

    func beginInteraction(at point: CGPoint? = nil) {
        stop()
        playScreen = screenForPlay()
        layout = bar.playMap(on:playScreen)
        mode = .relay
        let t = now
        lastScan = t
        changedAt = t
        activity = t
        previousCount = eventCount()
        lastSignal = Signal(point:point ?? pointer)
        ensureUpdates()
    }

    func startRelay(at point: CGPoint? = nil) {
        guard !bar.busy else { return }
        beginInteraction(at:point)
        bar.setKennelOpen(true)
        if let layout {
            arm(layout,at:changedAt)
        }
    }

    func stop() {
        generation += 1
        clearTransfer()
        bar.setKennelOpen(false)
        mode = .idle
        chooser = nil
        runners.removeAll()
        delivery = nil
        returnPicker.hide()
        storing = nil
        playScreen = nil
        buttons.hide()
        playedRips.removeAll()
        barkIndex = -1
        voice.stop()
        miss = nil
        timer?.invalidate()
        timer = nil
        trail.hide()
    }

    func layoutChanged() {
        generation += 1
        bar.cancelPending()
        stop()
        layout = nil
    }

    // Announce the reason only to VoiceOver. The visual cue is a head shake.
    func signalMiss(_ reason: String) {
        miss = Miss(reason:reason,start:now)
        if !testing && NSWorkspace.shared.isVoiceOverEnabled {
            NSAccessibility.post(element:NSApp as Any,notification:.announcementRequested,
                                 userInfo:[.announcement:reason,.priority:NSAccessibilityPriorityLevel.medium.rawValue])
        }
        ensureUpdates()
    }

    func play(_ name: String) {
        if !testing && UserDefaults.standard.bool(forKey:"sound") { NSSound(named:name)?.play() }
    }

    // Catch presses shorter than a frame without a key monitor. While
    // choosing, the per-icon buttons already own the left mouse events.
    func eventCount() -> UInt32 {
        var events: [CGEventType] = [.keyDown,.rightMouseDown,.otherMouseDown]
        if delivery != nil { events.append(.leftMouseDown) }
        return events.reduce(UInt32(0)) {
            $0 &+ CGEventSource.counterForEventType(.combinedSessionState,eventType:$1)
        }
    }

    private func readInput() -> Signal {
        let count = eventCount()
        let p = pointer
        let left = returnPicker.contains(p) || buttons.isTracking ||
            buttons.frames.contains(where:{ $0.contains(p) })
        let mask = NSEvent.pressedMouseButtons
        let interrupt = count != previousCount || (mask != 0 && !(left && mask == 1)) ||
            NSEvent.modifierFlags.contains(.command)
        previousCount = count
        return Signal(point:p,interrupt:interrupt,escape:CGEventSource.keyState(.combinedSessionState,key:53))
    }

    func ensureUpdates() {
        if timer != nil || testing { return }
        let loop = Timer(timeInterval:1/60,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let input = self.mode == .idle || self.bar.busy ? self.lastSignal : self.readInput()
                self.step(input)
            }
        }
        loop.tolerance = 0.003
        timer = loop
        RunLoop.main.add(loop,forMode:.common)
    }

    func step(_ input: Signal, paint: Bool = true) {
        let t = now
        if mode == .relay {
            stepRelay(input,at:t)
            lastSignal = input
            if paint && mode == .relay && !returnPicker.isVisible {
                trail.paint(time:t)
                showButtons()
            }
            return
        }
        // The animation stays up until the individual covers have taken over.
        if storing != nil { return }
        if let miss {
            if t-miss.start >= 0.78 { stop(); return }
        } else {
            return
        }
        if paint { trail.paint(time:t) }
    }
}
