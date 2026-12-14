import AppKit

/// An opaque copy of the empty menu background over one exact native slot.
/// No activation, status item, focus change or forwarding to the hidden app.
@MainActor
final class SlotCovers {
    private struct Key: Hashable {
        let display: CGDirectDisplayID
        let item: BarEntry.Identity
    }

    private final class Tile: NSView {
        let image: NSImage

        init(_ image: NSImage) {
            self.image = image
            super.init(frame:CGRect(origin:.zero,size:image.size))
            setAccessibilityElement(false)
        }

        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override var isOpaque: Bool { true }
        override var needsPanelToBecomeKey: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
        override func rightMouseUp(with event: NSEvent) {}
        override func rightMouseDragged(with event: NSEvent) {}
        override func otherMouseDown(with event: NSEvent) {}
        override func otherMouseUp(with event: NSEvent) {}
        override func otherMouseDragged(with event: NSEvent) {}
        override func scrollWheel(with event: NSEvent) {}

        override func draw(_ dirtyRect: NSRect) {
            image.draw(in:bounds,from:.zero,operation:.copy,fraction:1,respectFlipped:true,
                       hints:[.interpolation:NSImageInterpolation.none.rawValue])
        }
    }

    private var panels: [Key:EffectLayer] = [:]
    private var pending: [CGDirectDisplayID:[BarEntry.Identity:Mark]] = [:]
    private var tasks: [CGDirectDisplayID:Task<Void,Never>] = [:]

    private func cancel(_ display: CGDirectDisplayID) {
        tasks.removeValue(forKey:display)?.cancel()
        pending.removeValue(forKey:display)
    }

    private func rect(_ item: BarEntry, on screen: NSScreen) -> CGRect {
        CGRect(x:screen.frame.minX+item.frame.minX,y:screen.frame.maxY-item.frame.maxY,
               width:item.frame.width,height:item.frame.height)
    }

    func install(_ item: BarEntry, on screen: NSScreen, show: Bool = true) {
        guard let image = item.background, image.size == item.frame.size else { return }
        let key = Key(display:screen.barDisplayID,item:item.storageIdentity)
        let frame = rect(item,on:screen)
        let panel = panels[key] ?? EffectLayer(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],
                                               backing:.buffered,defer:false)
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        panel.isOpaque = true
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = false
        panel.contentView = Tile(image)
        panel.setFrame(frame,display:false)
        panel.level = NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
        if show {
            panel.orderFrontRegardless()
            panel.display()
        }
        panels[key] = panel
    }

    func discard(except keys: Set<BarEntry.Identity>) {
        for (display,items) in pending where !Set(items.keys).isSubset(of:keys) {
            cancel(display)
        }
        for key in panels.keys where !keys.contains(key.item) {
            panels.removeValue(forKey:key)?.orderOut(nil)
        }
    }

    /// Refresh a secondary copy or a changed row. A parked row has no hit
    /// area. Keep its tile in memory so showing the row requires no new read.
    func sync(_ rows: [(NSScreen,BarMap?)], hidden: Set<BarEntry.Identity>, refresh: Bool,
              capture: @escaping Desktop.Capture, failed: @escaping (Set<BarEntry.Identity>) -> Void,
              current: @escaping (NSScreen) -> BarMap?) {
        let displays = Set(rows.map { $0.0.barDisplayID })
        for display in tasks.keys where !displays.contains(display) { cancel(display) }
        for key in panels.keys where !displays.contains(key.display) {
            panels.removeValue(forKey:key)?.orderOut(nil)
        }
        for (screen,row) in rows {
            let display = screen.barDisplayID
            var needsTile = [BarEntry]()
            for id in hidden {
                let key = Key(display:display,item:id)
                guard let item = row?.slot(for:id) else {
                    panels[key]?.orderOut(nil)
                    continue
                }
                let frame = rect(item,on:screen)
                if let panel = panels[key], panel.frame.size == frame.size {
                    let moved = panel.frame != frame
                    if moved { panel.setFrame(frame,display:true) }
                    if !panel.isVisible { panel.orderFrontRegardless() }
                    if !moved && !refresh && pending[display]?[id] == nil { continue }
                } else {
                    panels.removeValue(forKey:key)?.orderOut(nil)
                }
                needsTile.append(item)
            }
            let desired = Dictionary(uniqueKeysWithValues:needsTile.map {
                ($0.storageIdentity, Mark(id:$0.identity,frame:$0.frame))
            })
            if !refresh && pending[display] == desired { continue }
            cancel(display)
            guard let row, !desired.isEmpty,
                  let region = BarRegion(screen:screen,map:row,targets:Array(desired.values),extractIcons:false)
            else { continue }
            pending[display] = desired
            // Retry a transient capture failure even if the layout stays
            // unchanged. Changes elsewhere must not restart a pending read.
            tasks[display] = Task { [weak self] in
                var missing = Set(desired.keys)
                for delay in [100,350,900] {
                    try? await Task.sleep(for:.milliseconds(delay))
                    guard !Task.isCancelled else { return }
                    guard let strip = await capture([region],nil)?.active, !Task.isCancelled,
                          screen.frame == strip.screenFrame, let fresh = current(screen) else { continue }
                    for id in missing {
                        guard var item = fresh.slot(for:id), let mark = desired[id],
                              item.identity == mark.id, item.frame == mark.frame,
                              let tile = strip.tile(for:item.frame) else { continue }
                        item.background = tile
                        self?.install(item,on:screen)
                        missing.remove(id)
                    }
                    if missing.isEmpty { break }
                }
                guard !Task.isCancelled, let self else { return }
                self.pending[display] = nil
                self.tasks[display] = nil
                // A new visible slot without a usable background must not
                // remain marked as hidden or block the user from retrying.
                guard !missing.isEmpty, let fresh = current(screen) else { return }
                let uncovered = missing.filter { id in
                    guard let item = fresh.slot(for:id), let mark = desired[id],
                          item.identity == mark.id, item.frame == mark.frame else { return false }
                    return self.panels[Key(display:display,item:id)]?.isVisible != true
                }
                if !uncovered.isEmpty { failed(uncovered) }
            }
        }
    }
}
