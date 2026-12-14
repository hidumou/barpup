import AppKit
import XCTest
@testable import BarPup

private extension Array where Element == BarEntry {
    var slots: [Mark] { map { Mark(id:$0.identity,frame:$0.frame) } }
}

/// Keep system slots fixed and delay receipts to test both sides of each handoff.
@MainActor
private final class LocalBar: StatusBackend {
    let id: UInt32 = 23
    var pid: Int32 = 71
    var busy: Bool { pending != nil }
    var tucked: Set<UInt32> = []
    var collapsed: Bool { !tucked.isEmpty }
    var pending: ((String?) -> Void)?
    var attempts = 0
    var hideRequests: [Mark] = []
    var received: [BarEntry] = []
    var restoreRequests: [BarEntry.Identity] = []
    var unavailable: Set<BarEntry.Identity> = []
    var destinationOffset: CGFloat = 0
    var hideScreen: NSScreen?
    var hidden = false
    var kennelOpen = false
    var menuTitles: [String]?
    var menuShortcuts: [String] = []

    // Keep all fixtures together on the right of any notch.
    private var playControl: CGRect {
        let width = NSScreen.screens.first?.frame.width ?? CGDisplayBounds(CGMainDisplayID()).width
        return CGRect(x:width-32,y:0,width:24,height:24)
    }

    private func playItem(_ index: Int) -> BarEntry {
        let window = id+UInt32(index)
        return BarEntry(id:window,name:"Fixture",icon:NSImage(size:NSSize(width:16,height:16)),
                        protected:false,
                        frame:playControl.offsetBy(dx:CGFloat(index-3)*32,dy:0),pid:pid)
    }

    func tuckedItems() -> [BarEntry] {
        (0..<3).map(playItem).filter { tucked.contains($0.id) }
    }

    func playMap(on screen: NSScreen? = nil) -> BarMap? {
        guard !busy, !hidden else { return nil }
        let entries = (0..<3).map(playItem).filter { !tucked.contains($0.id) }
        return BarMap(control:playControl,entries:entries)
    }

    var parked: BarMap?
    func handoffMap(on screen: NSScreen?) -> BarMap? {
        playMap(on:screen) ?? parked
    }

    func destination(for identity: BarEntry.Identity, on screen: NSScreen?) -> CGRect? {
        guard !unavailable.contains(identity) else { return nil }
        return tuckedItems().first { $0.identity == identity }?.frame.offsetBy(dx:destinationOffset,dy:0)
    }

    func hide(_ entries: [BarEntry], on screen: NSScreen?, completion: @escaping (String?) -> Void) {
        XCTAssertFalse(busy)
        XCTAssertFalse(entries.contains(where:\.protected))
        attempts += 1
        hideScreen = screen
        received = entries
        hideRequests += entries.slots
        pending = { error in
            if error == nil { self.tucked.formUnion(entries.map(\.id)) }
            completion(error)
        }
    }

    func expandAll(completion: @escaping (String?) -> Void) {
        XCTAssertFalse(busy)
        attempts += 1
        pending = { error in
            if error == nil { self.tucked.removeAll() }
            completion(error)
        }
    }

    func restore(_ identity: BarEntry.Identity, completion: @escaping (String?) -> Void) {
        XCTAssertFalse(busy)
        XCTAssertTrue(tuckedItems().contains { $0.identity == identity })
        attempts += 1
        restoreRequests.append(identity)
        pending = { error in
            if error == nil { self.tucked.remove(identity.window) }
            completion(error)
        }
    }

    func reply(_ error: String? = nil) {
        let callback = pending
        pending = nil
        callback?(error)
    }

    func cancelPending() { reply("取消") }
    func setKennelOpen(_ open: Bool) { kennelOpen = open }
    func popUp(_ menu: NSMenu) {
        let entries = menu.items.filter { !$0.isSeparatorItem }
        menuTitles = entries.map(\.title)
        menuShortcuts = entries.filter { !$0.keyEquivalent.isEmpty }.map(\.keyEquivalent)
        XCTAssertTrue(entries.allSatisfy { $0.submenu == nil && $0.action != nil })
    }
}

final class DesktopTests: XCTestCase {
    @MainActor
    func testContextMenuOnlyListsAvailableKennelActionsAndPreferences() async {
        let bar = LocalBar()
        let d = Desktop(bar:bar,testing:true)
        d.hasShortcut = false
        let settings = ["减少动态效果","音效","退出 BarPup"]
        d.contextMenu()
        XCTAssertEqual(bar.menuTitles,["收纳图标"]+settings)
        XCTAssertTrue(bar.menuShortcuts.isEmpty)
        d.hasShortcut = true
        d.contextMenu()
        XCTAssertEqual(bar.menuTitles,["收纳图标"]+settings)
        XCTAssertEqual(bar.menuShortcuts,["b"])
        bar.tucked = [bar.id]
        d.contextMenu()
        XCTAssertEqual(bar.menuTitles,["收纳图标","全部展开"]+settings)
        XCTAssertEqual(bar.menuShortcuts,["b"])
    }

    @MainActor
    func testExpandAllWaitsForReceipt() async {
        let bar = LocalBar()
        bar.tucked = [bar.id,bar.id+1]
        let d = Desktop(bar:bar,testing:true)
        d.expandAll()
        XCTAssertTrue(bar.busy)
        XCTAssertEqual(bar.tucked.count,2)
        XCTAssertNil(d.delivery)
        bar.reply()
        XCTAssertFalse(bar.collapsed)
        XCTAssertEqual(bar.playMap()?.entries.count,3)
        XCTAssertEqual(bar.attempts,1)
        XCTAssertNil(d.miss)
    }

    @MainActor
    func testSuccessiveSelectionsLeaveEachRemainingSlotInPlace() async throws {
        let bar = LocalBar()
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.forceReduced = true
        let initial = try XCTUnwrap(bar.playMap())
        let slots = initial.entries.slots
        let order = [slots[1],slots[0],slots[2]]
        for (index,mark) in order.enumerated() {
            d.toggleRelay()
            let board = try XCTUnwrap(d.chooser?.board)
            XCTAssertEqual(board.control,initial.control)
            XCTAssertEqual(board.stations,slots.filter { !order.prefix(index).contains($0) })
            for previous in order.prefix(index) {
                d.playInput(.down,at:previous.frame.center)
                d.playInput(.up,at:previous.frame.center)
                XCTAssertTrue(d.runners.isEmpty)
            }
            let p = mark.frame.center
            d.playInput(.down,at:p)
            d.playInput(.up,at:p)
            XCTAssertEqual(d.targets.map(\.mark),[mark])
            t += 1
            d.step(Signal(point:p),paint:false)
            XCTAssertEqual(bar.hideRequests,Array(order.prefix(index+1)))
            XCTAssertEqual(bar.attempts,index+1)
            bar.reply()
            XCTAssertEqual(d.mode,.idle)
            XCTAssertNil(d.miss)
            XCTAssertEqual(Set(d.coats.keys),Set(order.prefix(index+1).map(\.id)))
            XCTAssertEqual(bar.tuckedItems().slots,slots.filter { order.prefix(index+1).contains($0) })
        }
        XCTAssertEqual(bar.playMap()?.entries.count,0)
        d.expandAll()
        bar.reply()
        XCTAssertEqual(bar.playMap()?.entries.slots,slots)
        XCTAssertFalse(bar.collapsed)
    }

    @MainActor
    func testFailedSecondSelectionLeavesFirstSlotCoveredAndAllowsRetry() async throws {
        let bar = LocalBar()
        bar.tucked = [bar.id]
        let previous = try XCTUnwrap(bar.tuckedItems().slots.first)
        let visible = try XCTUnwrap(bar.playMap()).entries.slots
        let next = try XCTUnwrap(visible.last)
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.forceReduced = true
        d.coats[previous.id] = 4
        for retry in [false,true] {
            d.toggleRelay()
            XCTAssertEqual(d.chooser?.board.stations,visible)
            d.playInput(.down,at:next.frame.center)
            d.playInput(.up,at:next.frame.center)
            t += 1
            d.step(Signal(point:next.frame.center),paint:false)
            XCTAssertEqual(bar.received.slots,[next])
            bar.reply(retry ? nil : "无法覆盖图标")
            XCTAssertEqual(d.mode,.idle)
            XCTAssertEqual(d.miss == nil,retry)
            XCTAssertEqual(d.coats[previous.id],4)
            XCTAssertEqual(d.coats[next.id] != nil,retry)
            XCTAssertEqual(bar.tuckedItems().slots,retry ? [previous,next] : [previous])
            XCTAssertEqual(bar.playMap()?.entries.slots,retry ? [visible[0]] : visible)
        }
    }

    @MainActor
    func testRelayFinalFrameChecksIdentityEvenBetweenScans() async throws {
        let bar = LocalBar()
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.forceReduced = true
        d.toggleRelay()
        let p = try XCTUnwrap(d.relay?.board.stations.first?.frame.center)
        d.playInput(.down,at:p)
        d.playInput(.up,at:p)
        t += 0.8
        d.step(Signal(point:p),paint:false)
        XCTAssertNotNil(d.relay?.round)
        bar.pid += 1
        t += 0.06
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.attempts,0)
        XCTAssertEqual(d.mode,.idle)
        XCTAssertNotNil(d.miss)
    }

    @MainActor
    func testRelayWaitsForVisibleBarThenHidesOneAfterReducedMotion() async throws {
        let bar = LocalBar()
        bar.hidden = true
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.forceReduced = true
        d.toggleRelay()
        XCTAssertNil(d.relay)
        XCTAssertEqual(d.mode,.relay)
        t += 0.2
        d.step(Signal(point:.zero),paint:false)
        XCTAssertEqual(d.mode,.relay)
        bar.hidden = false
        t += 0.13
        d.step(Signal(point:.zero),paint:false)
        let mark = try XCTUnwrap(d.relay?.board.stations.first)
        let display = d.playScreen
        XCTAssertEqual(mark.id,BarEntry.Identity(window:bar.id,pid:bar.pid))
        let p = mark.frame.center
        d.step(Signal(point:p),paint:false)
        XCTAssertNil(d.relay?.round)
        d.playInput(.down,at:p)
        XCTAssertEqual(d.relay?.pressed,mark)
        d.playInput(.up,at:p)
        let round = try XCTUnwrap(d.relay?.round)
        XCTAssertEqual(round.target.mark,mark)
        t = round.start + 0.84
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(d.mode,.relay)
        XCTAssertEqual(bar.attempts,0)
        t = round.start + 0.85
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.hideRequests,[mark])
        XCTAssertEqual(bar.hideScreen,display)
        XCTAssertEqual(d.storing,mark.id)
        XCTAssertTrue(bar.busy)
        XCTAssertFalse(bar.collapsed)
        t += 1
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.attempts,1)
        bar.reply()
        XCTAssertNil(d.relay)
        XCTAssertNil(d.storing)
        XCTAssertNil(d.miss)
        XCTAssertNil(d.playScreen)
        XCTAssertNil(d.trail.surface)
        XCTAssertNil(d.timer)
        XCTAssertEqual(d.mode,.idle)
        XCTAssertTrue(bar.collapsed)
        XCTAssertEqual(bar.tuckedItems().map(\.identity),[mark.id])
    }

    @MainActor
    func testRelayFetchesOneIconThenSameDogDeliversItAndReturnsEmpty() async throws {
        let bar = LocalBar()
        var t = 5.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.toggle()
        XCTAssertTrue(bar.kennelOpen)
        let marks = try XCTUnwrap(d.relay).board.stations
        let mark = try XCTUnwrap(marks.first)
        let breed = try XCTUnwrap(d.relay?.breed)
        let p = mark.frame.center
        d.playInput(.down,at:p)
        XCTAssertEqual(d.relay?.pressed,mark)
        XCTAssertNil(d.relay?.round)
        d.playInput(.up,at:p)
        let round = try XCTUnwrap(d.relay?.round)
        XCTAssertNil(d.relay?.pressed)
        XCTAssertEqual(round.target.mark,mark)
        XCTAssertEqual(round.trip.goal,p)
        d.playInput(.down,at:p)
        d.playInput(.up,at:p)
        XCTAssertEqual(d.runners.count,1)
        XCTAssertEqual(d.relay?.round?.target.mark,mark)
        if !d.reduced {
            for time in [round.trip.arrive,round.trip.rip,round.trip.turn,round.trip.delivered] {
                t = time
                d.step(Signal(point:p),paint:false)
                XCTAssertEqual(d.mode,.relay)
                XCTAssertEqual(bar.attempts,0)
            }
        }
        t = d.reduced ? round.start+0.85 : round.end
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.hideRequests,[mark])
        XCTAssertTrue(bar.busy)
        t += 1
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.attempts,1)
        bar.reply()
        XCTAssertEqual(d.mode,.idle)
        XCTAssertNil(d.relay)
        XCTAssertTrue(bar.collapsed)
        XCTAssertFalse(bar.kennelOpen)
        XCTAssertNil(bar.playMap()?.entry(for:mark))

        d.toggle()
        let trip = try XCTUnwrap(d.delivery)
        XCTAssertEqual(trip.item.identity,BarEntry.Identity(window:bar.id,pid:bar.pid))
        XCTAssertEqual(trip.item.frame,mark.frame)
        XCTAssertEqual(trip.destination,p.x)
        XCTAssertEqual(trip.breed,breed)
        XCTAssertTrue(trip.siblings.isEmpty)
        XCTAssertFalse(d.returnPicker.isVisible)
        XCTAssertFalse(bar.busy)
        XCTAssertEqual(trip.frame(at:trip.start).center,trip.board.home)
        let arrival = d.reduced ? trip.start+0.3 : trip.arrival
        t = arrival-0.01
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.attempts,1)
        XCTAssertTrue(bar.collapsed)
        XCTAssertEqual(d.delivery?.frame(at:t).parcel,1)
        t = arrival
        d.step(Signal(point:p),paint:false)
        XCTAssertTrue(bar.busy)
        XCTAssertEqual(bar.attempts,2)
        t += 1
        d.step(Signal(point:p,escape:true),paint:false)
        let pending = try XCTUnwrap(d.delivery)
        guard case .handingOff = pending.phase else { return XCTFail("Missing handoff") }
        XCTAssertEqual(pending.frame(at:t).parcel,1)
        XCTAssertTrue(bar.collapsed)
        XCTAssertEqual(bar.attempts,2)
        bar.reply()
        XCTAssertFalse(bar.collapsed)
        XCTAssertEqual(d.layout?.entry(for:mark)?.identity,trip.item.identity)
        XCTAssertNil(d.coats[trip.item.identity])
        XCTAssertNil(d.miss)
        if !d.reduced {
            let homeward = try XCTUnwrap(d.delivery)
            guard case .returning(let back,let carrying) = homeward.phase else {
                return XCTFail("Dog did not return after handoff")
            }
            XCTAssertFalse(carrying)
            XCTAssertEqual(back.start,t)
            XCTAssertEqual(back.origin.parcel,0)
            XCTAssertEqual(back.origin.center.x,trip.landing.x,accuracy:0.001)
            t = (t+back.end)/2
            d.step(Signal(point:p),paint:false)
            XCTAssertEqual(d.mode,.relay)
            XCTAssertEqual(d.delivery?.frame(at:t).parcel,0)
            XCTAssertEqual(d.delivery?.frame(at:t).pose,.run)
            t = back.end
            d.step(Signal(point:p),paint:false)
        }
        XCTAssertEqual(d.mode,.idle)
        XCTAssertNil(d.delivery)
        XCTAssertEqual(bar.attempts,2)
    }

    @MainActor
    func testReturningMiddleIconTargetsItsOriginalSlotAndPreservesSiblings() async throws {
        enum Outcome: CaseIterable { case success, membershipChanged, unavailable, shifted, declined }
        for outcome in Outcome.allCases {
            let bar = LocalBar()
            bar.tucked = [bar.id,bar.id+1,bar.id+2]
            var t = 1.0
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            d.beginInteraction()
            let original = bar.tuckedItems().slots
            let chosen = bar.tuckedItems()[1]
            let siblings = original.filter { $0.id != chosen.identity }
            d.coats[chosen.identity] = 3
            if outcome == .unavailable { bar.unavailable.insert(chosen.identity) }
            d.sendBack(chosen)
            if outcome == .unavailable {
                XCTAssertEqual(d.mode,.idle)
                XCTAssertNil(d.delivery)
                XCTAssertNotNil(d.miss)
                XCTAssertEqual(bar.attempts,0)
                XCTAssertEqual(bar.tuckedItems().slots,original)
                continue
            }
            let trip = try XCTUnwrap(d.delivery)
            XCTAssertEqual(trip.item.identity,chosen.identity)
            XCTAssertEqual(trip.siblings,Set(siblings.map(\.id)))
            XCTAssertEqual(trip.destination,chosen.frame.midX)
            if outcome == .membershipChanged { bar.tucked.remove(bar.id) }
            if outcome == .shifted { bar.destinationOffset = -32 }
            t = d.reduced ? trip.start+0.3 : trip.arrival
            d.step(Signal(point:trip.landing),paint:false)
            if outcome == .membershipChanged || outcome == .shifted {
                XCTAssertEqual(bar.attempts,0)
                XCTAssertEqual(bar.tuckedItems().slots,outcome == .shifted ? original : Array(original.dropFirst()))
                XCTAssertNotNil(d.miss)
            } else {
                XCTAssertEqual(bar.attempts,1)
                XCTAssertTrue(bar.busy)
                XCTAssertEqual(bar.restoreRequests,[chosen.identity])
                XCTAssertEqual(bar.tuckedItems().slots,original)
                bar.reply(outcome == .declined ? "未确认送回" : nil)
                XCTAssertTrue(bar.collapsed)
                if outcome == .declined {
                    XCTAssertNotNil(d.miss)
                    XCTAssertEqual(d.coats[chosen.identity],3)
                    XCTAssertEqual(bar.tuckedItems().slots,original)
                    XCTAssertEqual(bar.playMap()?.entries.count,0)
                } else {
                    XCTAssertNil(d.miss)
                    XCTAssertNil(d.coats[chosen.identity])
                    XCTAssertEqual(bar.tuckedItems().slots,siblings)
                    XCTAssertEqual(d.layout?.entries.slots,[original[1]])
                }
                if let end = d.delivery?.end {
                    t = end
                    d.step(Signal(point:trip.landing),paint:false)
                }
            }
            XCTAssertEqual(d.mode,.idle)
            XCTAssertNil(d.delivery)
        }
    }

    @MainActor
    func testEscapeDuringDeliveryCarriesSameIconBackWithoutExpanding() async throws {
        let bar = LocalBar()
        bar.tucked = [bar.id]
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        let original = try XCTUnwrap(bar.tuckedItems().first)
        d.coats[original.identity] = 5
        d.toggle()
        let trip = try XCTUnwrap(d.delivery)
        t = d.reduced ? trip.start+0.15 : (trip.start+trip.arrival)/2
        let before = trip.frame(at:t)
        d.step(Signal(point:before.center,escape:true),paint:false)
        if !d.reduced {
            let cancelled = try XCTUnwrap(d.delivery)
            guard case .returning(let back,let carrying) = cancelled.phase else {
                return XCTFail("Escape did not turn the dog around")
            }
            XCTAssertTrue(carrying)
            XCTAssertEqual(cancelled.item.identity,original.identity)
            XCTAssertEqual(cancelled.breed,5)
            XCTAssertEqual(cancelled.frame(at:t).center,before.center)
            XCTAssertEqual(cancelled.frame(at:t).parcel,1)
            t = (t+back.end)/2
            d.step(Signal(point:before.center,escape:true),paint:false)
            XCTAssertEqual(d.delivery?.end,back.end)
            let midway = try XCTUnwrap(d.delivery?.frame(at:t))
            XCTAssertEqual(midway.parcel,1)
            XCTAssertLessThan(abs(midway.center.x-back.home.x),abs(before.center.x-back.home.x))
            t = back.end
            d.step(Signal(point:before.center,escape:true),paint:false)
        }
        XCTAssertEqual(d.mode,.idle)
        XCTAssertNil(d.delivery)
        t = trip.arrival+10
        d.step(Signal(point:.zero),paint:false)
        XCTAssertTrue(bar.collapsed)
        XCTAssertEqual(bar.tuckedItems().map(\.identity),[original.identity])
        XCTAssertEqual(bar.attempts,0)
        XCTAssertEqual(d.coats[original.identity],5)
        XCTAssertNil(d.miss)
    }

    @MainActor
    func testDeliveryRejectsReplacementFailedReceiptOrLateReply() async throws {
        enum Failure: CaseIterable { case replacedInTransit, replacedDuringHandoff, declined, layoutChanged }
        for failure in Failure.allCases {
            let bar = LocalBar()
            bar.tucked = [bar.id]
            var t = 1.0
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            let original = try XCTUnwrap(bar.tuckedItems().first)
            d.coats[original.identity] = 4
            d.toggle()
            let trip = try XCTUnwrap(d.delivery)
            if failure == .replacedInTransit { bar.pid += 1 }
            t = d.reduced ? trip.start+0.3 : trip.arrival
            d.step(Signal(point:trip.landing),paint:false)
            switch failure {
            case .replacedInTransit:
                XCTAssertEqual(bar.attempts,0)
                XCTAssertTrue(bar.collapsed)
            case .replacedDuringHandoff:
                XCTAssertTrue(bar.busy)
                bar.pid += 1
                bar.reply()
            case .declined:
                bar.reply("未确认展开")
                XCTAssertTrue(bar.collapsed)
            case .layoutChanged:
                let late = try XCTUnwrap(bar.pending)
                d.layoutChanged()
                late("过期回执")
                XCTAssertTrue(bar.collapsed)
            }
            XCTAssertEqual(d.mode,.idle)
            XCTAssertNil(d.delivery)
            XCTAssertFalse(bar.busy)
            XCTAssertEqual(d.miss == nil,failure == .layoutChanged)
            XCTAssertEqual(d.coats[original.identity],4)
        }
    }

    @MainActor
    func testRelayFailedHideReportsReasonAndLateReceiptAfterScreenChangeIsIgnored() async throws {
        for interrupted in [false,true] {
            let bar = LocalBar()
            var t = 1.0
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            d.forceReduced = true
            d.toggleRelay()
            let mark = try XCTUnwrap(d.relay?.board.stations.last)
            let p = mark.frame.center
            d.playInput(.down,at:p)
            d.playInput(.up,at:p)
            t += 1
            d.step(Signal(point:p),paint:false)
            XCTAssertEqual(bar.hideRequests,[mark])
            if interrupted {
                let late = try XCTUnwrap(bar.pending)
                d.layoutChanged()
                late("过期回执")
                XCTAssertNil(d.miss)
            } else {
                bar.reply("未确认收起")
                XCTAssertTrue(try XCTUnwrap(d.miss).reason.contains("未确认收起"))
                t += 0.8
                d.step(Signal(point:p),paint:false)
                XCTAssertNil(d.miss)
                XCTAssertNil(d.playScreen)
            }
            XCTAssertEqual(d.mode,.idle)
            XCTAssertNil(d.storing)
            XCTAssertFalse(bar.busy)
            XCTAssertFalse(bar.collapsed)
        }
    }

    @MainActor
    func testRelayRefreshesBeforePressButRejectsReplacementDuringGestureOrRip() async throws {
        var t = 9.0
        let bar = LocalBar()
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.startRelay(at:.zero)
        let p = try XCTUnwrap(d.relay?.board.stations.first).frame.center
        bar.pid += 1
        t += 0.25
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(d.relay?.hover?.id,BarEntry.Identity(window:bar.id,pid:bar.pid))
        d.playInput(.down,at:p)
        bar.pid += 1
        d.playInput(.up,at:p)
        XCTAssertEqual(d.mode,.idle)
        for released in [false,true] {
            d.startRelay(at:p)
            d.playInput(.down,at:p)
            if released { d.playInput(.up,at:p) }
            bar.pid += 1
            t += 0.25
            d.step(Signal(point:p),paint:false)
            XCTAssertEqual(d.mode,.idle)
            XCTAssertNil(d.relay)
        }
        XCTAssertEqual(bar.attempts,0)
    }

    @MainActor
    func testRelayRecallPreservesThePreviouslyHiddenGroupAtEveryStage() async throws {
        enum Stage: CaseIterable { case waiting, pressed, windup, outbound, biting, torn, returning }
        enum Recall: CaseIterable { case kennel, escape, shortcut }
        for stage in Stage.allCases {
            for recall in Recall.allCases {
                let bar = LocalBar()
                bar.tucked = [bar.id]
                var t = 1.0
                let d = Desktop(bar:bar,testing:true,uptime:{ t })
                d.toggleRelay()
                let mark = try XCTUnwrap(d.relay?.board.stations.first)
                let p = mark.frame.center
                if stage != .waiting {
                    d.playInput(.down,at:p)
                    XCTAssertEqual(d.relay?.pressed,mark)
                }
                if stage != .waiting && stage != .pressed {
                    d.playInput(.up,at:p)
                    let round = try XCTUnwrap(d.relay?.round)
                    let trip = round.trip
                    switch stage {
                    case .windup: t = (round.start+trip.depart)/2
                    case .outbound: t = (trip.depart+trip.arrive)/2
                    case .biting: t = (trip.arrive+trip.rip)/2
                    case .torn: t = (trip.rip+trip.turn)/2
                    case .returning: t = (trip.turn+trip.delivered)/2
                    case .waiting, .pressed: break
                    }
                    if d.reduced { t = round.start+0.4 }
                    d.step(Signal(point:p),paint:false)
                }
                let context = "\(stage), \(recall)"
                XCTAssertEqual(d.mode,.relay,context)
                switch recall {
                case .kennel: d.toggle()
                case .escape: d.step(Signal(point:p,escape:true),paint:false)
                case .shortcut: d.toggleRelay()
                }
                if !d.reduced {
                    XCTAssertEqual(d.mode,.relay,context)
                    let end = try XCTUnwrap(d.relay?.recall?.end,context)
                    XCTAssertGreaterThan(end,t,context)
                    if stage == .waiting || stage == .pressed || stage == .windup {
                        XCTAssertEqual(end-t,0.2,accuracy:0.1,context)
                    }
                    // A held Escape can also generate repeated key-down events.
                    t = (t+end)/2
                    let held = recall == .escape
                    d.step(Signal(point:p,interrupt:held,escape:held),paint:false)
                    XCTAssertEqual(d.mode,.relay,context)
                    XCTAssertEqual(d.relay?.recall?.end,end,context)
                    t = end
                    d.step(Signal(point:p,escape:held),paint:false)
                }
                XCTAssertEqual(d.mode,.idle,context)
                XCTAssertNil(d.relay)
                d.playInput(.up,at:p)
                t += 100
                d.step(Signal(point:p),paint:false)
                XCTAssertEqual(bar.attempts,0)
                XCTAssertEqual(bar.tucked,[bar.id])
            }
        }
    }

    @MainActor
    func testRelayReducedMotionEscapeCancelsImmediatelyBeforeHide() async throws {
        let bar = LocalBar()
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.forceReduced = true
        d.toggleRelay()
        let p = try XCTUnwrap(d.relay?.board.stations.first).frame.center
        d.playInput(.down,at:p)
        d.playInput(.up,at:p)
        t = try XCTUnwrap(d.relay?.round).start+0.84
        d.step(Signal(point:p,escape:true),paint:false)
        XCTAssertEqual(d.mode,.idle)
        XCTAssertNil(d.relay)
        t += 1
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.attempts,0)
    }

    @MainActor
    func testRelayReleasingOverAnotherIconOrOutsideBarAllowsRetry() async throws {
        let bar = LocalBar()
        let d = Desktop(bar:bar,testing:true)
        d.toggleRelay()
        let marks = try XCTUnwrap(d.relay).board.stations
        let first = try XCTUnwrap(marks.first)
        let last = try XCTUnwrap(marks.last)
        let p = last.frame.center
        let outside = CGPoint(x:p.x,y:first.frame.maxY+16)
        for end in [p,outside] {
            d.playInput(.down,at:first.frame.center)
            XCTAssertEqual(d.relay?.pressed,first)
            d.playInput(.drag,at:end)
            d.playInput(.up,at:end)
            XCTAssertEqual(d.mode,.relay)
            XCTAssertNil(d.relay?.pressed)
            XCTAssertNil(d.relay?.round)
            XCTAssertEqual(bar.attempts,0)
        }
        d.playInput(.down,at:p)
        d.playInput(.up,at:p)
        XCTAssertEqual(d.relay?.round?.target.mark,last)
    }

    @MainActor
    func testRelayIdleTimeoutDoesNotDiscardACommittedRun() async throws {
        let bar = LocalBar()
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.toggleRelay()
        let mark = try XCTUnwrap(d.relay?.board.stations.last)
        let p = mark.frame.center
        d.step(Signal(point:p),paint:false)
        d.playInput(.down,at:p)
        d.playInput(.up,at:p)
        let round = try XCTUnwrap(d.relay?.round)
        let end = d.reduced ? round.start+0.85 : round.end
        t = end-0.01
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(d.mode,.relay)
        XCTAssertEqual(bar.attempts,0)
        // A late frame must finish the run even with a stationary pointer.
        t = max(end,round.start+21)
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(bar.hideRequests,[mark])
        bar.reply()
        XCTAssertTrue(bar.collapsed)
    }

    @MainActor
    func testRelayEscapeAndInterrupt() async throws {
        var t = 9.0
        let bar = LocalBar()
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        let p = try XCTUnwrap(bar.playMap()?.entries.first).frame.center
        for signal in [Signal(point:p,escape:true),Signal(point:p,interrupt:true)] {
            d.startRelay(at:p)
            d.playInput(.down,at:p)
            if signal.escape { d.playInput(.up,at:p) }
            d.step(signal,paint:false)
            if !d.reduced {
                XCTAssertEqual(d.mode,.relay)
                t = try XCTUnwrap(d.relay?.recall?.end)
                d.step(Signal(point:p),paint:false)
            }
            XCTAssertEqual(d.mode,.idle)
            XCTAssertNil(d.relay)
        }
        XCTAssertEqual(bar.attempts,0)
    }

    @MainActor
    func testRelayTimeoutExitsImmediately() async throws {
        var t = 9.0
        let bar = LocalBar()
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        let p = try XCTUnwrap(bar.playMap()?.entries.first).frame.center
        d.startRelay(at:p)
        t += 20
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(d.mode,.idle)
        d.startRelay(at:p)
        t += 90
        d.step(Signal(point:.zero),paint:false)
        XCTAssertEqual(d.mode,.idle)
        bar.hidden = true
        d.startRelay(at:p)
        t += 8
        d.step(Signal(point:p),paint:false)
        XCTAssertEqual(d.mode,.idle)
        XCTAssertEqual(bar.attempts,0)
    }

    @MainActor
    func testTransferSuppliesOnlyTheChosenSlotBackgroundAndOriginalIcon() async throws {
        for cancel in [false,true] {
            let bar = LocalBar()
            var t = 1.0
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            let icon = NSImage(size:CGSize(width:17,height:11))
            d.capture = { regions,_ in
                guard let area = regions.first, let target = area.targets.last,
                      let pixels = CGContext(data:nil,width:Int(area.region.width),height:Int(area.region.height),
                                             bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                // A wrong crop still has the right size. Only the chosen slot is blue.
                pixels.setFillColor(CGColor(red:1,green:0,blue:0,alpha:1))
                pixels.fill(CGRect(origin:.zero,size:area.region.size))
                pixels.setFillColor(CGColor(red:0,green:0,blue:1,alpha:1))
                pixels.fill(target.frame.offsetBy(dx:-area.region.minX,dy:-area.region.minY))
                guard let source = pixels.makeImage() else { return nil }
                let image = NSImage(cgImage:source,size:area.region.size)
                let strip = BarStrip(screenFrame:area.screenFrame,region:area.region,image:image)
                let icons = Dictionary(uniqueKeysWithValues:area.targets.map { ($0.id,StatusArtwork(window:icon,glyph:icon)) })
                return TransferImages(active:strip,others:[],icons:icons)
            }
            d.toggleRelay()
            let mark = try XCTUnwrap(d.relay?.board.stations.last)
            let point = mark.frame.center
            d.playInput(.down,at:point)
            d.playInput(.up,at:point)
            await d.captureTask?.value
            let run = try XCTUnwrap(d.relay?.round)
            XCTAssertTrue(run.target.icon === icon)
            XCTAssertTrue(d.transfer?.active.region.contains(mark.frame) == true)
            t = d.reduced ? run.start+0.75 : run.trip.rip+0.3
            d.step(Signal(point:point),paint:false)
            XCTAssertEqual(bar.attempts,0)
            t = d.reduced ? run.start+0.85 : run.end
            d.step(Signal(point:point,escape:cancel),paint:false)
            XCTAssertNil(d.captureTask)
            if cancel {
                XCTAssertEqual(bar.attempts,0)
                XCTAssertNil(d.transfer)
                XCTAssertNil(d.relay?.round)
                d.stop()
            } else {
                XCTAssertTrue(bar.busy)
                XCTAssertEqual(bar.received.count,1)
                let entry = try XCTUnwrap(bar.received.first)
                XCTAssertEqual(entry.identity,mark.id)
                XCTAssertEqual(entry.frame,mark.frame)
                XCTAssertEqual(entry.background?.size,mark.frame.size)
                let tile = try XCTUnwrap(entry.background?.cgImage(forProposedRect:nil,context:nil,hints:nil))
                let center = try XCTUnwrap(NSBitmapImageRep(cgImage:tile).colorAt(x:tile.width/2,y:tile.height/2))
                XCTAssertGreaterThan(center.blueComponent,0.9)
                XCTAssertLessThan(center.redComponent,0.1)
                XCTAssertTrue(entry.icon === icon)
                XCTAssertTrue(d.transfer?.icons[mark.id]?.glyph === icon)
                XCTAssertEqual(d.storing,mark.id)
                // LocalBar deliberately returns no live map while busy.
                t += 0.9
                d.step(Signal(point:point),paint:false)
                XCTAssertEqual(bar.attempts,1)
                XCTAssertTrue(d.transfer?.active.region.contains(mark.frame) == true)
                bar.reply()
                XCTAssertNil(d.transfer)
                XCTAssertNil(d.trail.surface)
                XCTAssertTrue(bar.collapsed)
            }
        }
    }

    @MainActor
    func testLateOrMissingArtworkLeavesEverySlotUncovered() async throws {
        for cancel in [false,true] {
            var t = 1.0
            let bar = LocalBar()
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            d.forceReduced = true
            d.capture = { _,_ in nil }
            d.toggleRelay()
            let mark = try XCTUnwrap(d.relay?.board.stations.first)
            let point = mark.frame.center
            d.playInput(.down,at:point)
            d.playInput(.up,at:point)
            let pending = try XCTUnwrap(d.captureTask)
            t += 1
            d.step(Signal(point:point),paint:false)
            XCTAssertEqual(d.relay?.round?.stage(at:t,reduced:true),.approaching)
            XCTAssertEqual(bar.attempts,0)
            if cancel { d.cancelRelay() }
            await pending.value
            XCTAssertEqual(d.miss == nil,cancel)
            XCTAssertNil(d.captureTask)
            XCTAssertNil(d.transfer)
            XCTAssertEqual(bar.attempts,0)
            XCTAssertTrue(bar.received.isEmpty)
            XCTAssertEqual(bar.playMap()?.entries.count,3)
            XCTAssertEqual(d.mode,.idle)
        }
    }

    @MainActor
    func testThreeDogsLaunchOnReleaseAndCommitTogetherAfterLastReturn() async throws {
        let bar = LocalBar()
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.toggleRelay()
        let marks = try XCTUnwrap(d.chooser?.board.stations)
        let chosen = [marks[1],marks[2],marks[0]]
        for (index,mark) in chosen.enumerated() {
            let p = mark.frame.center
            d.playInput(.down,at:p)
            XCTAssertEqual(d.chooser?.pressed,mark)
            XCTAssertEqual(d.runners.count,index)
            d.playInput(.up,at:p)
            XCTAssertEqual(d.runners.count,index+1)
            d.playInput(.down,at:p)
            d.playInput(.up,at:p)
            XCTAssertEqual(d.runners.count,index+1)
            t += 0.11
            d.step(Signal(point:p),paint:false)
        }
        let rounds = d.runners.compactMap(\.round)
        let breeds = d.runners.map(\.breed)
        XCTAssertEqual(Set(breeds).count,3)
        XCTAssertEqual(rounds.map(\.target.mark),chosen)
        XCTAssertTrue(rounds.allSatisfy { $0.frame(at:rounds[2].trip.depart+0.1) != nil })
        let ends = rounds.map { d.reduced ? $0.start+0.85 : $0.end }
        t = try XCTUnwrap(ends.min())
        d.step(Signal(point:.zero),paint:false)
        XCTAssertEqual(bar.attempts,0)
        t = try XCTUnwrap(ends.max())
        d.step(Signal(point:.zero),paint:false)
        XCTAssertEqual(bar.attempts,1)
        XCTAssertEqual(bar.hideRequests,chosen)
        bar.reply()
        XCTAssertEqual(chosen.compactMap { d.coats[$0.id] },breeds)
        XCTAssertEqual(bar.tucked.count,3)
        XCTAssertNil(d.relay)
        XCTAssertEqual(d.mode,.idle)
    }

    @MainActor
    func testLastDogWaitsForARealPressAndEscapeRecallsTheWholeBatch() async throws {
        var t = 1.0
        let bar = LocalBar()
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        d.toggleRelay()
        let marks = try XCTUnwrap(d.chooser?.board.stations)
        let p = marks[0].frame.center
        d.playInput(.down,at:p)
        d.playInput(.up,at:p)
        let first = try XCTUnwrap(d.runners.first?.round)
        let q = marks[2].frame.center
        d.playInput(.down,at:q)
        t = first.end+0.05
        d.step(Signal(point:q),paint:false)
        XCTAssertEqual(bar.attempts,0)
        d.playInput(.up,at:q)
        XCTAssertEqual(d.runners.count,2)
        t += 0.52
        d.step(Signal(point:q,escape:true),paint:false)
        XCTAssertNil(d.chooser)
        if !d.reduced {
            let recalls = d.runners.compactMap(\.recall)
            XCTAssertEqual(recalls.count,2)
            t = try XCTUnwrap(recalls.map(\.end).max())
            d.step(Signal(point:q,escape:true),paint:false)
        }
        XCTAssertEqual(d.mode,.idle)
        XCTAssertNil(d.relay)
        XCTAssertEqual(bar.attempts,0)
    }

    @MainActor
    func testActivationCapturesOnceAndIdenticalOwnersKeepTheirOwnArtwork() async throws {
        let bar = LocalBar()
        var t = 1.0
        let d = Desktop(bar:bar,testing:true,uptime:{ t })
        var calls = 0
        d.capture = { regions,_ in
            calls += 1
            guard let area = regions.first else { return nil }
            let background = BarStrip(screenFrame:area.screenFrame,region:area.region,image:NSImage(size:area.region.size))
            let icons = Dictionary(uniqueKeysWithValues:area.targets.map { mark in
                (mark.id,StatusArtwork(window:NSImage(size:mark.frame.size),glyph:NSImage(size:CGSize(width:16,height:14))))
            })
            return TransferImages(active:background,others:[],icons:icons)
        }
        d.toggleRelay()
        await d.captureTask?.value
        let marks = try XCTUnwrap(d.chooser?.board.stations)
        XCTAssertTrue(d.runners.isEmpty)
        XCTAssertEqual(d.transfer?.icons.count,marks.count)
        for mark in marks {
            d.playInput(.down,at:mark.frame.center)
            d.playInput(.up,at:mark.frame.center)
            XCTAssertTrue(d.runners.last?.round?.target.icon === d.transfer?.icons[mark.id]?.glyph)
            t += 0.1
            d.step(Signal(point:mark.frame.center),paint:false)
        }
        XCTAssertEqual(calls,1)
        XCTAssertEqual(Set(d.targets.map { ObjectIdentifier($0.icon) }).count,3)
        d.layoutChanged()
        XCTAssertNil(d.transfer)
        XCTAssertTrue(d.runners.isEmpty)
        XCTAssertEqual(bar.attempts,0)
    }

    @MainActor
    func testAutoHiddenRowCanFinishOnlyWithMatchingParkedIdentities() async throws {
        for replaced in [false,true] {
            var t = 1.0
            let bar = LocalBar()
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            d.toggleRelay()
            let mark = try XCTUnwrap(d.chooser?.board.stations.first)
            d.playInput(.down,at:mark.frame.center)
            d.playInput(.up,at:mark.frame.center)
            if replaced { bar.pid += 1 }
            bar.parked = bar.playMap()
            bar.hidden = true
            t += 0.25
            d.step(Signal(point:.zero),paint:false)
            XCTAssertTrue(d.rowParked)
            XCTAssertTrue(d.buttons.frames.isEmpty)
            t += 15
            d.step(Signal(point:.zero),paint:false)
            XCTAssertEqual(bar.hideRequests,replaced ? [] : [mark])
            if !replaced { bar.reply() }
            XCTAssertEqual(bar.collapsed,!replaced)
        }
    }

    @MainActor
    func testAutoHiddenRowCanReturnDuringAnActiveRunWithoutLosingTargets() async throws {
        for replace in [true,false] {
            var t = 1.0
            let bar = LocalBar()
            let d = Desktop(bar:bar,testing:true,uptime:{ t })
            d.toggleRelay()
            let marks = try XCTUnwrap(d.chooser?.board.stations)
            for mark in marks.prefix(2) {
                d.playInput(.down,at:mark.frame.center)
                d.playInput(.up,at:mark.frame.center)
            }
            bar.hidden = true
            t += 0.25
            d.step(Signal(point:.zero),paint:false)
            XCTAssertTrue(d.rowParked)
            XCTAssertEqual(d.runners.count,2)
            XCTAssertEqual(bar.attempts,0)
            bar.hidden = false
            if replace { bar.pid += 1 }
            t += 0.25
            d.step(Signal(point:.zero),paint:false)
            XCTAssertFalse(d.rowParked)
            t += 15
            d.step(Signal(point:.zero),paint:false)
            XCTAssertEqual(bar.attempts,replace ? 0 : 1)
            XCTAssertEqual(bar.hideRequests,replace ? [] : Array(marks.prefix(2)))
            if !replace { bar.reply() }
        }
    }
}
