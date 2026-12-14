import AppKit

/// Carry one tucked icon to its native landing slot. Until the handoff,
/// Escape can bring it back without touching the real menu bar.
struct ReturnJourney {
    let item: BarEntry
    let breed: Int
    let board: RelayBoard
    let start: Double
    let arrival: Double
    let destination: CGFloat
    let landing: CGPoint
    let height: CGFloat
    let right: Bool
    let siblings: Set<BarEntry.Identity>
    private(set) var phase: Phase = .carrying
    enum Phase {
        case carrying
        case handingOff
        case returning(FetchRecall, withIcon: Bool)
    }

    init(item: BarEntry, breed: Int, board: RelayBoard, destination: CGFloat,
         siblings: Set<BarEntry.Identity>, start: Double) {
        self.item = item
        self.destination = destination
        self.breed = breed
        self.board = board
        self.start = start
        self.siblings = siblings
        height = min(22,board.lane.height*0.76)
        right = destination > board.home.x
        let x = destination + (right ? -1 : 1)*height*1.04
        landing = CGPoint(x:min(board.lane.maxX-height,max(board.lane.minX+height,x)),y:board.home.y)
        arrival = start+0.16+FetchTrip.travel(landing.x-board.home.x)*1.08
    }

    var end: Double? {
        if case .returning(let back,_) = phase { return back.end }
        return nil
    }

    func frame(at t: Double) -> FetchFrame {
        if case .returning(let back,_) = phase { return back.frame(at:t) }
        let age = max(0,t-start)
        let s = FetchTrip.pace((age-0.16)/(arrival-start-0.16))
        let d = landing.x-board.home.x
        let center = CGPoint(x:board.home.x+d*s,y:board.home.y-1.5*sin(.pi*s))
        let step = abs(d)*s/56+min(age,arrival-start)*1.35
        let h = height*(0.45+0.55*FetchTrip.smooth(age/0.21))
        return FetchFrame(center:center,height:h,right:right,pose:.carry,phase:step,parcel:1)
    }

    mutating func cancel(at t: Double) {
        guard case .carrying = phase else { return }
        let back = FetchRecall(origin:frame(at:t),home:board.home,start:t,carrying:true)
        phase = .returning(back,withIcon:true)
    }

    mutating func handOff() { phase = .handingOff }

    mutating func delivered(at t: Double, to position: CGPoint) {
        var origin = frame(at:t)
        let x = position.x+(right ? -1 : 1)*height*1.04
        origin.center.x = min(board.lane.maxX-height,max(board.lane.minX+height,x))
        origin.parcel = 0
        phase = .returning(FetchRecall(origin:origin,home:board.home,start:t,hurried:false),withIcon:false)
    }

    func draw(at t: Double, reduced: Bool) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.clip(to:board.lane)
        if reduced {
            HoundArt.pup(breed,center:board.porch,height:board.pupHeight,phase:0,jaw:0)
            return
        }
        var pose = frame(at:t)
        if case .handingOff = phase {
            let drop = FetchTrip.smooth((t-arrival)/0.22)
            pose.pose = .bite
            pose.shake = 0.55*drop
            pose.jaw = drop
        }
        RelayArt.dog(breed,frame:pose,carrying:item.icon)
    }
}

extension Desktop {
    func retrieve() {
        guard !bar.busy, bar.collapsed else { return }
        let tucked = bar.tuckedItems()
        guard let first = tucked.first else { expandAll(); return }
        beginInteraction()
        guard let screen = playScreen, let map = layout else {
            missRelay("请显示菜单栏后重试")
            return
        }
        if tucked.count == 1 {
            sendBack(first)
        } else {
            returnPicker.show(tucked,control:map.control,screen:screen) { [weak self] item in
                self?.sendBack(item)
            }
        }
    }

    func sendBack(_ selected: BarEntry) {
        guard mode == .relay, delivery == nil, !bar.busy else { return }
        let items = bar.tuckedItems()
        guard let item = items.first(where:{ $0.identity == selected.identity && !$0.protected }),
              let map = bar.playMap(on:playScreen), map.control == layout?.control else {
            missRelay("找不到原来的图标")
            return
        }
        guard let slot = bar.destination(for:item.identity,on:playScreen) else {
            missRelay("当前屏幕上找不到原来的位置")
            return
        }
        let siblings = Set(items.map(\.identity)).subtracting([item.identity])
        delivery = ReturnJourney(item:item,breed:coats[item.identity] ?? 3,board:relayBoard(map),
                                 destination:slot.midX,siblings:siblings,start:now)
        bar.setKennelOpen(true)
        previousCount = eventCount()
        if !testing { trail.paint(time:now) }
    }

    func stepDelivery(_ input: Signal, at t: Double) {
        guard let trip = delivery else { return }
        switch trip.phase {
        case .returning(let back,_):
            if t >= back.end { stop() }
        case .handingOff:
            break
        case .carrying:
            if input.escape || input.interrupt { cancelRelay(); return }
            guard t >= (reduced ? trip.start+0.3 : trip.arrival) else { return }
            let active = Set(bar.tuckedItems().map(\.identity))
            guard active == trip.siblings.union([trip.item.identity]),
                  bar.destination(for:trip.item.identity,on:playScreen)?.midX == trip.destination,
                  let current = bar.playMap(on:playScreen), current.control == trip.board.control else {
                missRelay("收纳区发生变化，已取消送回")
                return
            }
            delivery?.handOff()
            let epoch = generation
            let finish: (String?) -> Void = { [weak self] error in
                guard let self, self.generation == epoch else { return }
                if let error { self.missRelay(error); return }
                guard let fresh = self.bar.playMap(on:self.playScreen),
                      let visible = fresh.entries.first(where:{ $0.storageIdentity == trip.item.identity }),
                      Set(self.bar.tuckedItems().map(\.identity)) == trip.siblings else {
                    self.missRelay("未确认送回，请检查菜单栏")
                    return
                }
                self.clearTransfer()
                self.layout = fresh
                self.coats.removeValue(forKey:trip.item.identity)
                self.play("Pop")
                if self.reduced { self.stop() }
                else { self.delivery?.delivered(at:self.now,to:visible.frame.center) }
            }
            if trip.siblings.isEmpty { bar.expandAll(completion:finish) }
            else { bar.restore(trip.item.identity,completion:finish) }
        }
    }
}
