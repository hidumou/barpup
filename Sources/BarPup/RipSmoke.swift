import AppKit
import ScreenCaptureKit

/// The disposable process owns exactly three status items. Different widths
/// let the test match each display copy to its drawing without taking a screenshot.
@MainActor
enum RelayFixtures {
    static func install() -> [NSStatusItem] {
        [18,22,26].enumerated().map { index,length in
            let item = NSStatusBar.system.statusItem(withLength:CGFloat(length))
            item.button?.image = glyph(index)
            return item
        }
    }

    private static func glyph(_ index: Int) -> NSImage {
        NSImage(size:NSSize(width:13,height:13),flipped:false) { rect in
            [NSColor.systemOrange,.systemBlue,.systemGreen][index].setFill()
            NSBezierPath(roundedRect:rect,xRadius:CGFloat(index*3),yRadius:CGFloat(index*3)).fill()
            return true
        }
    }

    // Inspect only the centres of this child process's disposable items in
    // the final screen composition. An opaque panel with the original glyph
    // baked into its wallpaper would pass window hit tests but fail here.
    static func colors(_ slots: [BarEntry], screen: NSScreen, child: Process) async -> [NSColor]? {
        guard child.isRunning, slots.count == 3, slots.allSatisfy({ $0.pid == child.processIdentifier }),
              let content = try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true),
              let display = content.displays.first(where:{ $0.displayID == screen.barDisplayID }) else { return nil }
        let filter = SCContentFilter(display:display,excludingWindows:[])
        if #available(macOS 14.2, *) { filter.includeMenuBar = true }
        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.width = 6
        config.height = 6
        var colors = [NSColor]()
        for slot in slots {
            let origin = CGDisplayBounds(screen.barDisplayID).origin
            let global = slot.frame.offsetBy(dx:origin.x,dy:origin.y)
            guard content.windows.contains(where:{
                $0.windowID == slot.id && $0.owningApplication?.processID == child.processIdentifier && $0.frame == global
            }) else { return nil }
            config.sourceRect = CGRect(x:slot.frame.midX-3,y:slot.frame.midY-3,width:6,height:6)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config),
                  let color = NSBitmapImageRep(cgImage:image).colorAt(x:3,y:3)?.usingColorSpace(.sRGB) else { return nil }
            colors.append(color)
        }
        return colors
    }

    static func synthetic(_ regions: [BarRegion], child: Process) -> TransferImages? {
        guard child.isRunning, child.executableURL == Bundle.main.executableURL else { return nil }
        var icons = [BarEntry.Identity:StatusArtwork]()
        var strips = [BarStrip]()
        for area in regions {
            guard !area.targets.isEmpty,
                  area.targets.allSatisfy({ $0.id.pid == child.processIdentifier }) else { return nil }
            if area.extractIcons {
                let marks = area.targets.sorted { $0.frame.width < $1.frame.width }
                guard marks.count == 3, Set(marks.map(\.frame.width)).count == 3 else { return nil }
                for (index,mark) in marks.enumerated() {
                    let ink = glyph(index)
                    let window = NSImage(size:mark.frame.size,flipped:false) { rect in
                        ink.draw(at:CGPoint(x:rect.midX-ink.size.width/2,y:rect.midY-ink.size.height/2),
                                 from:.zero,operation:.sourceOver,fraction:1)
                        return true
                    }
                    icons[mark.id] = StatusArtwork(window:window,glyph:ink)
                }
            }
            let image = NSImage(size:area.region.size,flipped:false) { rect in
                NSColor(calibratedWhite:0.4,alpha:1).setFill()
                rect.fill()
                return true
            }
            strips.append(BarStrip(screenFrame:area.screenFrame,region:area.region,image:image))
        }
        guard let first = strips.first else { return nil }
        return TransferImages(active:first,others:Array(strips.dropFirst()),icons:icons)
    }
}

extension AppDelegate {
    // Ask WindowServer where a click would go. Exercise local actions directly,
    // without creating mouse events, moving the pointer or activating an app.
    func ripTest() async {
        guard testing, let executable = Bundle.main.executableURL else { exit(1) }
        setbuf(stdout,nil)
        let d = desktop!
        let secondary = CommandLine.arguments.contains("--secondary")
        let synthetic = CommandLine.arguments.contains("--synthetic-art")
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let child = Process()
        child.executableURL = executable
        child.arguments = ["--fixture"]
        func finish(_ ok: Bool, _ reason: String) -> Never {
            print(ok ? "PASS" : "FAIL",reason,d.miss?.reason ?? "")
            d.stop()
            bar.shutdown()
            if child.isRunning { child.terminate() }
            exit(ok ? 0 : 1)
        }
        guard !secondary || NSScreen.screens.count > 1,
              let screen = secondary ? NSScreen.screens.last : NSScreen.screens.first else {
            finish(false,"requested display is unavailable")
        }
        if synthetic {
            let capture: Desktop.Capture = { regions,_ in RelayFixtures.synthetic(regions,child:child) }
            d.capture = capture
            bar.capture = capture
            print("Testing with synthetic fixture art and a solid background")
        } else if !CGPreflightScreenCaptureAccess() {
            finish(false,"screen recording unavailable; use --relay-test --synthetic-art for fixture-only artwork")
        }
        do { try child.run() } catch { finish(false,error.localizedDescription) }
        bar.fixtureProcess = child
        let pid = child.processIdentifier
        let bounds = screen.frame
        func global(_ frame: CGRect) -> CGRect {
            CGRect(x:bounds.minX+frame.minX,y:bounds.maxY-frame.maxY,width:frame.width,height:frame.height)
        }
        func hit(_ point: CGPoint) -> Int {
            NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0)
        }
        func panel(_ frame: CGRect) -> NSWindow? {
            let rect = global(frame)
            guard let window = NSApp.window(withWindowNumber:hit(rect.center)), window.isVisible,
                  window.frame == rect, !window.ignoresMouseEvents, !window.canBecomeKey,
                  !window.canBecomeMain, window.styleMask.contains(.nonactivatingPanel) else { return nil }
            return window
        }
        func waitUntil(_ seconds: Double, _ ready: () -> Bool) async -> Bool {
            let limit = d.now+seconds
            repeat {
                guard child.isRunning, d.miss == nil else { return false }
                if ready() { return true }
                try? await Task.sleep(nanoseconds:16_000_000)
                d.step(Signal(point:.zero))
            } while d.now < limit
            return false
        }
        func native() -> [BarEntry] {
            bar.rawMap(on:screen)?.entries.filter { $0.pid == pid }.sorted { $0.frame.minX < $1.frame.minX } ?? []
        }
        func atRest() -> Bool {
            d.mode == .idle && !bar.busy && d.trail.surface == nil &&
                d.buttons.frames.isEmpty && !d.returnPicker.isVisible
        }
        guard await waitUntil(6,{
            let slots = native()
            return slots.count == 3 && slots.allSatisfy { !$0.protected && hit(global($0.frame).center) == Int($0.id) }
        }) else { finish(false,"expected three visible native fixture windows on requested display") }

        func launch() async -> [BarEntry] {
            d.startRelay(at:.zero)
            guard await waitUntil(10,{
                guard d.playScreen == screen, let marks = d.chooser?.board.stations,
                      marks.count == 3, d.transfer?.icons.count == 3,
                      d.buttons.frames == marks.map(\.frame) else { return false }
                return marks.allSatisfy {
                    $0.id.pid == pid && panel($0.frame)?.level == .popUpMenu
                }
            }) else { finish(false,"only the three fixture icons should become active buttons") }
            let slots = native()
            guard slots.count == 3, Set(slots.map(\.storageIdentity)).count == 3 else {
                finish(false,"each fixture must have a distinct native identity")
            }
            for item in slots {
                let p = item.frame.center
                d.playInput(.down,at:p)
                guard d.chooser?.pressed?.id == item.identity else { finish(false,"press must arm the hit icon") }
                d.playInput(.up,at:p)
                guard let target = d.runners.last?.round?.target, target.mark.id == item.identity,
                      target.storageKey == item.storageIdentity,
                      target.icon === d.transfer?.icons[item.identity]?.glyph else {
                    finish(false,"each release must give its own icon to one dog")
                }
            }
            guard d.runners.count == 3, Set(d.runners.map(\.breed)).count == 3 else {
                finish(false,"three separate dogs must leave the kennel")
            }
            return slots
        }
        typealias ID = BarEntry.Identity
        func matches(_ original: [BarEntry], hidden: [ID]) -> Bool {
            guard let playable = bar.playMap(on:screen), bar.tuckedItems().map(\.identity) == hidden,
                  bar.collapsed == !hidden.isEmpty else { return false }
            let current = native()
            guard current.count == original.count else { return false }
            for (slot,live) in zip(original,current) {
                let covered = hidden.contains(slot.storageIdentity)
                let rect = global(slot.frame)
                guard slot.identity == live.identity, slot.storageIdentity == live.storageIdentity,
                      slot.frame == live.frame, playable.entries.contains(where:{ $0.identity == slot.identity }) != covered
                else { return false }
                if covered {
                    guard let mask = panel(slot.frame), mask.level.rawValue == NSWindow.Level.statusBar.rawValue+1,
                          mask.isOpaque, mask.alphaValue == 1, !mask.hasShadow, let view = mask.contentView,
                          view.isOpaque, view.acceptsFirstMouse(for:nil),
                          view.hitTest(mask.convertPoint(fromScreen:rect.center)) === view,
                          hit(CGPoint(x:rect.minX+2,y:rect.minY+2)) == mask.windowNumber,
                          hit(CGPoint(x:rect.maxX-2,y:rect.maxY-2)) == mask.windowNumber else { return false }
                } else if hit(rect.center) != Int(slot.id) { return false }
            }
            return true
        }

        let first = await launch()
        if !d.reduced {
            guard await waitUntil(3,{ d.runners.count == 3 && d.runners.allSatisfy {
                $0.round?.frame(at:d.now)?.pose == .run
            } }) else { finish(false,"all three dogs must run concurrently") }
        }
        d.step(Signal(point:.zero,escape:true))
        guard d.buttons.frames.isEmpty, d.reduced || (d.runners.count == 3 &&
              d.runners.allSatisfy({ $0.recall != nil }) && d.trail.surface?.isVisible == true),
              await waitUntil(12,{ atRest() && matches(first,hidden:[]) }) else {
            finish(false,"Escape should recall every dog and leave native windows reachable")
        }
        print("PASS Escape recalls the pack without covering any item")

        let before = synthetic ? nil : await RelayFixtures.colors(first,screen:screen,child:child)
        let slots = await launch()
        let empty = slots.compactMap { slot -> NSColor? in
            guard let tile = d.transfer?.active.tile(for:slot.frame),
                  let image = tile.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return nil }
            return NSBitmapImageRep(cgImage:image).colorAt(x:image.width/2,y:image.height/2)?.usingColorSpace(.sRGB)
        }
        func verifyPixels(_ slots: [BarEntry], _ expected: [Bool]) async -> Bool {
            if synthetic { return true }
            guard let before, empty.count == 3,
                  let after = await RelayFixtures.colors(slots,screen:screen,child:child) else { return false }
            func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
                let red = abs(a.redComponent-b.redComponent)
                let green = abs(a.greenComponent-b.greenComponent)
                let blue = abs(a.blueComponent-b.blueComponent)
                return max(red,green,blue)
            }
            for i in expected.indices {
                let target = expected[i] ? empty[i] : before[i]
                let other = expected[i] ? before[i] : empty[i]
                // The inactive display dims its icons. Compare with the measured
                // empty slot and original, not a fixed brightness threshold.
                if distance(after[i],target) > 0.06 || distance(after[i],target)+0.02 >= distance(after[i],other) {
                    print("Fixture pixel mismatch",i,before[i],empty[i],after[i])
                    return false
                }
            }
            return true
        }

        let order = slots.reversed().map(\.storageIdentity)
        let originals = Dictionary(uniqueKeysWithValues:zip(order,d.targets.reversed().map(\.icon)))
        guard await waitUntil(35,atRest), await waitUntil(2,{ matches(slots,hidden:order) }),
              bar.tuckedItems().allSatisfy({ $0.icon === originals[$0.identity] }) else {
            finish(false,"each real fixture must stay in place beneath a full-size click-blocking panel")
        }
        guard await verifyPixels(slots,[true,true,true]) else { finish(false,"fixture images still visible in screen pixels") }
        print("PASS all three original windows remain in place and only the masks receive clicks")

        let selected = slots[1]
        let remaining = order.filter { $0 != selected.storageIdentity }
        for cancel in [true,false] {
            d.toggle()
            guard let layout = d.layout, d.returnPicker.isVisible else { finish(false,"missing return picker") }
            let strip = ReturnStrip(count:3,control:layout.control,screenWidth:bounds.width)
            let cell = strip.cell(1).offsetBy(dx:strip.frame.minX-strip.initialOffset,dy:strip.frame.minY)
            let point = global(cell).center
            guard await waitUntil(1,{ NSApp.window(withWindowNumber:hit(point)) != nil }),
                  let picker = NSApp.window(withWindowNumber:hit(point)),
                  picker.styleMask.contains(.nonactivatingPanel), !picker.canBecomeKey,
                  !picker.ignoresMouseEvents, picker.frame.contains(point),
                  let button = picker.contentView?.hitTest(picker.convertPoint(fromScreen:point)),
                  button.accessibilityRole() == .button, button.accessibilityPerformPress(),
                  let trip = d.delivery, !d.returnPicker.isVisible,
                  trip.item.identity == selected.storageIdentity, trip.item.icon === originals[selected.storageIdentity],
                  trip.destination == selected.frame.midX else {
                finish(false,"middle picker button must send its original image to its exact slot")
            }
            let arrival = d.reduced ? trip.start+0.3 : trip.arrival
            guard await waitUntil(arrival-trip.start+1,{ d.now >= (trip.start+arrival)/2 }),
                  case .carrying = d.delivery?.phase, matches(slots,hidden:order) else {
                finish(false,"all masks must still be in place before arrival")
            }
            if cancel { d.step(Signal(point:.zero,escape:true)) }
            if !d.reduced {
                guard await waitUntil(arrival-trip.start+2,{
                    guard case .returning(let home,let carrying) = d.delivery?.phase else { return false }
                    return carrying == cancel && home.carrying == cancel &&
                        (cancel || d.now >= arrival) && matches(slots,hidden:cancel ? order : remaining)
                }) else { finish(false,"only a successful delivery may release the original slot") }
            }
            guard await waitUntil(15,{ atRest() && matches(slots,hidden:cancel ? order : remaining) }) else {
                finish(false,"sibling masks and original window positions must be preserved")
            }
            print(cancel ? "PASS Escape keeps the selected icon covered" : "PASS delivery releases only the middle slot")
        }
        guard await verifyPixels(slots,[true,false,true]) else { finish(false,"only the middle glyph should be visible") }
        d.expandAll()
        guard await waitUntil(3,{ atRest() && matches(slots,hidden:[]) }),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == front,
              NSApp.keyWindow == nil else { finish(false,"expand all must restore native hit testing and preserve focus") }
        guard await verifyPixels(slots,[false,false,false]) else { finish(false,"fixture colors must match after restore") }
        if !synthetic { print("PASS screen pixels confirm hidden, selective restoration and original colors") }
        finish(true,"all three original windows are reachable at their original positions")
    }
}
