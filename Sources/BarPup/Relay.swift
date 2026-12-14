import AppKit

extension CGRect {
    var center: CGPoint { CGPoint(x:midX,y:midY) }
}

// Use display-local frames for hit testing and a window/PID pair for identity.
struct Mark: Equatable {
    let id: BarEntry.Identity
    let frame: CGRect
}

struct Target {
    let mark: Mark
    var icon: NSImage
    var storageKey: BarEntry.Identity?
}

/// Keep each tear anchored to a visible window, PID and frame. The real
/// status items stay put and are never addressed by the click layer.
struct RelayBoard: Equatable {
    let stations: [Mark]
    let control: CGRect
    let lane: CGRect

    @MainActor
    static func notch(on screen: NSScreen) -> CGRect? {
        notch(frame: screen.frame, topInset: screen.safeAreaInsets.top,
              left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
    }

    // AppKit supplies global bottom-left coordinates. The effect layer uses
    // local top-left Quartz points, including when the display origin is offset.
    static func notch(frame: CGRect, topInset: CGFloat, left: CGRect?, right: CGRect?) -> CGRect? {
        guard topInset > 0, topInset < frame.height, let left, let right,
              !left.isEmpty, !right.isEmpty,
              abs(left.maxY - frame.maxY) <= 1, abs(right.maxY - frame.maxY) <= 1,
              left.maxX > frame.minX, right.minX < frame.maxX, left.maxX < right.minX else { return nil }
        return CGRect(x: left.maxX - frame.minX, y: 0, width: right.minX - left.maxX, height: topInset)
    }

    init(_ layout: BarMap, width: CGFloat, notch: CGRect?) {
        control = layout.control
        let h = layout.control.maxY
        // Stay on the kennel's side of the camera. On a flat display leave
        // most of the row to the front app without asking for AX access.
        let left = notch.map { layout.control.midX > $0.midX ? $0.maxX : 0 } ?? 0
        let right = notch.map { layout.control.midX > $0.midX ? width : $0.minX } ?? width
        lane = CGRect(x:left,y:0,width:right-left,height:h)
        let frames = layout.entries.map(\.frame) + [layout.control]
        stations = layout.entries.filter { item in
            let f = item.frame
            return !item.protected && (18...68).contains(f.width)
                && f.minX >= left && f.maxX <= right && abs(f.minY) <= 1 && abs(f.maxY-h) <= 1
                && frames.filter { $0.intersects(f) }.count == 1
        }.map { Mark(id:$0.identity,frame:$0.frame) }
            .sorted { $0.frame.midX < $1.frame.midX }
    }

    var home: CGPoint { control.center }
    var porch: CGPoint { CGPoint(x:home.x,y:home.y+lane.height*0.12) }
    var pupHeight: CGFloat { min(16,lane.height*0.62,control.width*0.68) }

    // Other icons may update on a long run. Recheck only the lane,
    // the kennel and the window that was actually clicked.
    func preserves(_ mark: Mark, from original: RelayBoard) -> Bool {
        control == original.control && lane == original.lane && stations.contains(mark)
    }

    func station(at point: CGPoint) -> Mark? {
        stations.first { $0.frame.contains(point) }
    }
}

extension BarMap {
    func entry(for mark: Mark) -> BarEntry? {
        entries.first { !$0.protected && mark.id == $0.identity && mark.frame == $0.frame }
    }
}

struct Relay {
    static let barkInterval = 2.45
    let board: RelayBoard
    let breed: Int
    let readyAt: Double
    private(set) var hover: Mark?
    private(set) var pressed: Mark?
    private(set) var round: RelayRound?
    private(set) var recall: FetchRecall?
    var waiting: Bool { round == nil && recall == nil }

    init(board: RelayBoard, breed: Int = Int.random(in:0..<6), readyAt: Double = 0) {
        self.board = board
        self.breed = breed
        self.readyAt = readyAt
    }

    mutating func point(_ p: CGPoint) {
        guard waiting else { return }
        hover = board.station(at:p)
    }

    mutating func press(_ p: CGPoint) {
        guard waiting, pressed == nil else { return }
        point(p)
        pressed = hover
    }

    mutating func abandonPress() {
        pressed = nil
        hover = nil
    }

    mutating func drag(_ p: CGPoint) {
        guard let pressed else { return }
        if !pressed.frame.contains(p) {
            self.pressed = nil
            hover = nil
        }
    }

    mutating func release(_ p: CGPoint, now: Double, artwork: (Mark) -> Target) {
        guard waiting, let pressed else { return }
        self.pressed = nil
        point(p)
        guard hover == pressed else { return }
        round = RelayRound(target:artwork(pressed),start:now,board:board)
    }

    // A cold ScreenCaptureKit request can outlast a very short hop. Pause
    // just before contact so the first bite and the entire return stay visible.
    mutating func waitForArtwork(at t: Double, reduced: Bool) {
        guard let run = round else { return }
        let contact = reduced ? run.start+0.4 : run.trip.arrive
        let delay = t-contact+1.0/60
        if delay > 0 {
            round = RelayRound(target:run.target,start:run.start+delay,board:board)
        }
    }

    mutating func setArtwork(_ icon: NSImage) {
        round?.target.icon = icon
    }

    func waitingFrame(at t: Double, reduced: Bool) -> FetchFrame {
        let age = reduced ? 0 : max(0,t-(round?.start ?? readyAt))
        let beat = age.truncatingRemainder(dividingBy:Self.barkInterval)
        let yap = reduced ? 0 : max(0,1-min(abs(beat-0.08),abs(beat-0.26))/0.093)
        let p = CGPoint(x:board.porch.x,y:board.porch.y-0.9*yap)
        return FetchFrame(center:p,height:board.pupHeight,right:false,pose:.wait,
                          phase:age*1.4,jaw:yap,portrait:true)
    }

    mutating func callHome(at t: Double) {
        guard recall == nil else { return }
        let frame = round?.frame(at:t) ?? waitingFrame(at:t,reduced:false)
        recall = FetchRecall(origin:frame,home:board.home,start:t)
        // No armed press or pending hide survives cancellation.
        pressed = nil
        hover = nil
        round = nil
    }
}
