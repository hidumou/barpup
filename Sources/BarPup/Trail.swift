import AppKit

/// A click-through surface confined to the current menu bar.
final class EffectLayer: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class Trail: NSView {
    unowned let desktop: Desktop
    private(set) var surface: EffectLayer?
    private var time: Double = 0

    init(desktop: Desktop) {
        self.desktop = desktop
        super.init(frame:.zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func hide() {
        surface?.orderOut(nil)
        surface?.contentView = nil
        surface = nil
    }

    private func show(_ view: NSView, in rect: CGRect) -> EffectLayer {
        let layer = EffectLayer(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],
                        backing:.buffered,defer:false)
        layer.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        layer.ignoresMouseEvents = true
        layer.isOpaque = false
        layer.backgroundColor = .clear
        layer.hasShadow = false
        layer.isReleasedWhenClosed = false
        layer.animationBehavior = .none
        layer.hidesOnDeactivate = false
        view.frame = NSRect(origin:.zero,size:rect.size)
        layer.contentView = view
        layer.setFrame(rect,display:false)
        // Apply the level last. NSPanel configuration can reset it.
        layer.level = NSWindow.Level(rawValue:NSWindow.Level.popUpMenu.rawValue+1)
        layer.orderFrontRegardless()
        return layer
    }

    func paint(time t: Double) {
        time = t
        let screen = desktop.mainFrame
        let height = desktop.barHeight
        let rect = CGRect(x:screen.minX,y:screen.maxY-height,width:screen.width,height:height)
        if surface?.frame != rect {
            hide()
            surface = show(self,in:rect)
        }
        needsDisplay = true
    }

    /// Move the pixels, never the hit target. Every unclaimed item keeps
    /// rocking until the final handoff, even while other dogs are carrying.
    private func drawRow(at t: Double, committed: Bool) {
        let d = desktop
        guard let game = d.chooser, let images = d.transfer else { return }
        let marks = game.board.stations.filter {
            images.icons[$0.id] != nil && (committed || d.layout?.entry(for:$0) != nil)
        }
        images.active.draw(only:marks.map(\.frame))
        let runs = Dictionary(uniqueKeysWithValues:d.runners.compactMap { dog in
            dog.round.map { ($0.target.mark.id,$0) }
        })
        for (index,mark) in marks.enumerated() {
            guard let icon = images.icons[mark.id]?.window else { continue }
            if let run = runs[mark.id] {
                if !committed && run.stage(at:t,reduced:d.reduced) == .approaching {
                    stamp(icon,in:mark.frame)
                }
            } else if committed {
                stamp(icon,in:mark.frame)
            } else {
                RelayArt.wiggle(icon,in:mark.frame,index:index,elapsed:t-game.readyAt,
                                hovered:game.hover == mark,reduced:d.reduced)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using:.copy)
        let d = desktop
        guard !d.rowParked else { return }
        if d.storing != nil {
            drawRow(at:time,committed:true)
            return
        }
        if let delivery = d.delivery {
            delivery.draw(at:time,reduced:d.reduced)
        } else if let relay = d.relay {
            drawRow(at:time,committed:false)
            if d.runners.isEmpty || d.reduced {
                RelayArt.draw(relay,at:time,reduced:d.reduced)
            } else {
                for dog in d.runners where time >= (dog.round?.start ?? 0) {
                    RelayArt.draw(dog,at:time,reduced:false)
                }
            }
        } else if let miss = d.miss {
            let elapsed = max(0,time-miss.start)
            let shake = d.reduced ? 0 : 2.6*sin(elapsed*25)*max(0,1-elapsed/0.62)
            let scale = d.reduced ? 1 : 1-FetchTrip.smooth((elapsed-0.57)/0.2)
            HoundArt.pup(3,center:CGPoint(x:d.anchor.x+shake,y:d.barHeight/2),
                         height:min(20,d.barHeight-2)*scale,phase:0.5,jaw:0)
        } else if d.mode == .relay {
            // Wait for an automatically hidden menu bar to slide into view.
            let phase = d.reduced ? 0 : time-d.changedAt
            HoundArt.pup(3,center:CGPoint(x:d.anchor.x,y:4+2*sin(phase*5)),
                         height:18,phase:phase,jaw:0)
        }
    }
}
