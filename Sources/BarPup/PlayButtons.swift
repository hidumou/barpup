import AppKit

/// A separate, nonactivating hit surface for each playable slot. A single
/// full-width panel would swallow clicks in the gaps, even with nil hit tests.
@MainActor
final class PlayButtons {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private final class Button: NSView {
        weak var owner: PlayButtons?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var needsPanelToBecomeKey: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            addCursorRect(bounds,cursor:.pointingHand)
        }

        // AppKit sends the entire drag and mouse-up to the view that received
        // mouse-down, even when the pointer moves into another status item.
        override func mouseDown(with event: NSEvent) { owner?.receive(event,from:self) }
        override func mouseDragged(with event: NSEvent) { owner?.receive(event,from:self) }
        override func mouseUp(with event: NSEvent) { owner?.receive(event,from:self) }
        override func rightMouseDown(with event: NSEvent) { owner?.cancel() }
        override func otherMouseDown(with event: NSEvent) { owner?.cancel() }
        override func cancelOperation(_ sender: Any?) { owner?.cancel() }
    }

    private let onDown: (CGPoint) -> Void
    private let onDrag: (CGPoint) -> Void
    private let onUp: (CGPoint) -> Void
    private let onCancel: () -> Void
    private var panels: [Panel] = []
    private var mainFrame = CGRect.zero
    private weak var pressed: Button?
    private(set) var frames: [CGRect] = []
    var isTracking: Bool { pressed != nil }

    init(onDown: @escaping (CGPoint) -> Void, onDrag: @escaping (CGPoint) -> Void,
         onUp: @escaping (CGPoint) -> Void, onCancel: @escaping () -> Void) {
        self.onDown = onDown
        self.onDrag = onDrag
        self.onUp = onUp
        self.onCancel = onCancel
    }

    func show(frames: [CGRect], mainFrame: CGRect) {
        let screen = CGRect(origin:.zero,size:mainFrame.size)
        let visible = frames.map { $0.intersection(screen) }.filter { !$0.isEmpty }
        guard self.frames != visible || self.mainFrame != mainFrame else { return }
        guard !isTracking else { cancel(); return }
        hide()
        self.mainFrame = mainFrame
        self.frames = visible
        for frame in visible {
            let rect = CGRect(x:mainFrame.minX+frame.minX,y:mainFrame.maxY-frame.maxY,
                              width:frame.width,height:frame.height)
            let panel = Panel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],
                              backing:.buffered,defer:false)
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
            panel.isOpaque = false
            // WindowServer may pass clicks through pixels with zero alpha.
            panel.backgroundColor = .black.withAlphaComponent(0.02)
            panel.hasShadow = false
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            panel.isMovable = false
            panel.becomesKeyOnlyIfNeeded = true
            let button = Button(frame:CGRect(origin:.zero,size:rect.size))
            button.owner = self
            panel.contentView = button
            panel.setFrame(rect,display:false)
            panel.level = .popUpMenu
            panels.append(panel)
            panel.orderFrontRegardless()
            panel.display()
        }
    }

    func hide() {
        pressed = nil
        frames.removeAll()
        for panel in panels {
            (panel.contentView as? Button)?.owner = nil
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
            panel.contentView = nil
        }
        panels.removeAll()
    }

    private func cancel() {
        hide()
        onCancel()
    }

    private func receive(_ event: NSEvent, from button: Button) {
        guard let window = button.window, event.window === window,
              event.modifierFlags.intersection([.command,.control]).isEmpty else { cancel(); return }
        let location = window.convertPoint(toScreen:event.locationInWindow)
        let point = CGPoint(x:location.x-mainFrame.minX,y:mainFrame.maxY-location.y)
        guard CGRect(origin:.zero,size:mainFrame.size).contains(point) else { cancel(); return }
        switch event.type {
        case .leftMouseDown:
            guard pressed == nil, frames.contains(where:{ $0.contains(point) }) else { cancel(); return }
            pressed = button
            onDown(point)
        case .leftMouseDragged:
            if pressed === button { onDrag(point) }
        case .leftMouseUp:
            guard pressed === button else { return }
            pressed = nil
            onUp(point)
        default: break
        }
    }
}
