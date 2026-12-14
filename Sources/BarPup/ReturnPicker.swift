import AppKit

/// The newest icon sits directly below the kennel. Leave a partial icon at
/// the far end when more choices are available by scrolling.
struct ReturnStrip {
    static let slot: CGFloat = 34
    let frame: CGRect
    let width: CGFloat
    let newestOnRight: Bool
    var initialOffset: CGFloat { newestOnRight ? width-frame.width : 0 }

    init(count: Int, control: CGRect, screenWidth: CGFloat) {
        let slot = Self.slot
        newestOnRight = control.midX >= screenWidth/2
        width = CGFloat(count)*slot
        let room = max(control.midX,screenWidth-control.midX)+slot/2-4
        let visible = min(width,room,8.5*slot)
        let x = newestOnRight ? control.midX+slot/2-visible : control.midX-slot/2
        frame = CGRect(x:max(4,min(x,screenWidth-visible-4)),y:control.maxY+3,width:visible,height:slot)
    }

    func cell(_ index: Int) -> CGRect {
        let slot = Self.slot
        let x = CGFloat(index)*slot
        return CGRect(x:newestOnRight ? width-slot-x : x,y:0,width:slot,height:slot)
    }

    func scrolled(from x: CGFloat, by delta: CGPoint) -> CGFloat {
        let shift = abs(delta.x) > abs(delta.y) ? -delta.x : (newestOnRight ? delta.y : -delta.y)
        return min(width-frame.width,max(0,x+shift))
    }
}

@MainActor
final class ReturnPicker {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private final class Strip: NSClipView {
        var layoutInfo: ReturnStrip?
        override func scrollWheel(with event: NSEvent) {
            guard let layoutInfo else { return }
            let unit = event.hasPreciseScrollingDeltas ? 1 : ReturnStrip.slot
            let delta = CGPoint(x:event.scrollingDeltaX*unit,y:event.scrollingDeltaY*unit)
            scroll(to:CGPoint(x:layoutInfo.scrolled(from:bounds.minX,by:delta),y:0))
        }
    }

    private final class Icon: NSView {
        var choose: (() -> Void)?
        var image: NSImage?
        private var armed = false { didSet { needsDisplay = true } }
        private var hovering = false { didSet { needsDisplay = true } }
        override var needsPanelToBecomeKey: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(visibleRect,cursor:.pointingHand) }

        override func draw(_ dirtyRect: NSRect) {
            let padding: CGFloat = armed ? 6 : hovering ? 2 : 4
            if let image { stamp(image,in:bounds.insetBy(dx:padding,dy:padding)) }
        }

        override func mouseEntered(with event: NSEvent) { hovering = true }
        override func mouseExited(with event: NSEvent) { hovering = false }
        private func inside(_ event: NSEvent) -> Bool {
            visibleRect.contains(convert(event.locationInWindow,from:nil))
        }
        override func mouseDown(with event: NSEvent) { armed = inside(event) }
        override func mouseDragged(with event: NSEvent) { if !inside(event) { armed = false } }
        override func mouseUp(with event: NSEvent) {
            let selected = armed && inside(event)
            armed = false
            if selected { choose?() }
        }
        override func accessibilityPerformPress() -> Bool {
            guard let choose else { return false }
            choose()
            return true
        }
    }

    private var panel: Panel?
    private var area = CGRect.zero
    var isVisible: Bool { panel?.isVisible == true }
    func contains(_ point: CGPoint) -> Bool { isVisible && area.contains(point) }

    func show(_ items: [BarEntry], control: CGRect, screen: NSScreen, select: @escaping (BarEntry) -> Void) {
        hide()
        guard !items.isEmpty else { return }
        let layout = ReturnStrip(count:items.count,control:control,screenWidth:screen.frame.width)
        area = layout.frame
        let frame = CGRect(x:screen.frame.minX+area.minX,y:screen.frame.maxY-area.maxY,
                           width:area.width,height:area.height)
        let window = Panel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        window.isMovable = false
        window.level = .popUpMenu

        let surface = NSVisualEffectView(frame:CGRect(origin:.zero,size:frame.size))
        surface.material = .menu
        surface.blendingMode = .behindWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 10
        surface.layer?.masksToBounds = true
        let strip = Strip(frame:surface.bounds)
        strip.layoutInfo = layout
        strip.drawsBackground = false
        let row = NSView(frame:CGRect(x:0,y:0,width:layout.width,height:area.height))
        for (index,item) in items.enumerated() {
            let button = Icon(frame:layout.cell(index))
            button.image = item.icon
            button.setAccessibilityElement(true)
            button.setAccessibilityRole(.button)
            button.setAccessibilityLabel("找回" + item.name)
            button.addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.mouseEnteredAndExited,.inVisibleRect],
                                                  owner:button,userInfo:nil))
            button.choose = { [weak self,weak window] in
                guard let self, let window, self.panel === window else { return }
                self.hide()
                select(item)
            }
            row.addSubview(button)
        }
        strip.documentView = row
        surface.addSubview(strip)
        window.contentView = surface
        strip.scroll(to:CGPoint(x:layout.initialOffset,y:0))
        panel = window
        window.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        area = .zero
    }
}
