import AppKit
import XCTest
@testable import BarPup

final class RelayTests: XCTestCase {
    private func item(_ x: Int, width: CGFloat = 24, protected: Bool = false) -> BarEntry {
        BarEntry(id: UInt32(x), name: "Test", icon: NSImage(size: NSSize(width: 16, height: 16)),
                 protected: protected,
                 frame: CGRect(x: CGFloat(x), y: 0, width: width, height: 24), pid: 42)
    }

    private func board(_ entries: [BarEntry]? = nil, control: CGFloat = 1152, notch: CGRect? = nil) -> RelayBoard {
        let layout = BarMap(control: CGRect(x: control, y: 0, width: 24, height: 24),
                            entries: entries ?? (0..<7).map { item(930 + 30 * $0) })
        return RelayBoard(layout, width: 1200, notch: notch)
    }

    func testNotchCoordinatesUseLocalTopLeftAndSafeAreaInset() {
        let notch = CGRect(x: 700, y: 0, width: 200, height: 36)
        let frame = CGRect(x: -1600, y: -200, width: 1600, height: 1000)
        let left = CGRect(x: -1600, y: 764, width: 700, height: 36)
        let right = CGRect(x: -700, y: 764, width: 700, height: 36)
        XCTAssertEqual(RelayBoard.notch(frame: frame, topInset: 36, left: left, right: right), notch)
        XCTAssertNil(RelayBoard.notch(frame: frame, topInset: 0, left: left, right: right))
        XCTAssertNil(RelayBoard.notch(frame: frame, topInset: 36, left: nil, right: right))
        XCTAssertNil(RelayBoard.notch(frame: frame, topInset: 36, left: left, right: left))
    }

    func testBothDirectionsStayOnKennelSideOfNotch() {
        let notch = CGRect(x: 520, y: 0, width: 160, height: 24)
        let entries = [960, 900, 930, 670, 255, 195, 225].map { item($0) }
        for control in [CGFloat(380), 1152] {
            let b = board(entries, control: control, notch: notch)
            let expected: [CGFloat] = control < 520 ? [195, 225, 255] : [900, 930, 960]
            XCTAssertEqual(b.stations.map(\.frame.minX), expected)
            XCTAssertTrue(control < 520 ? b.lane.maxX <= notch.minX : b.lane.minX >= notch.maxX)
        }
    }

    func testSparseBarOnlyOffersRealItemsAndNeverOffersKennel() {
        let sparse = board([item(1080)])
        XCTAssertEqual(sparse.stations.count, 1)
        XCTAssertNil(sparse.station(at: sparse.home))
        XCTAssertEqual(sparse.stations.last?.id, .init(window:1080,pid:42))
        var edge = sparse.lane.minX
        for station in sparse.stations {
            XCTAssertGreaterThanOrEqual(station.frame.minX, edge)
            XCTAssertEqual(sparse.station(at: station.frame.center), station)
            edge = station.frame.maxX
        }
        let crowded = board([item(790, protected: true)])
        XCTAssertTrue(crowded.stations.isEmpty)
    }

    private func artwork(_ mark: Mark) -> Target { Target(mark:mark,icon:HoundArt.statusIcon()) }

    func testProtectedOverlappingAndUnsuitableFramesCannotLaunch() {
        let hidden = [item(870, protected: true), item(910), item(915), item(995, width: 17), item(1030, width: 72)]
        let b = board(hidden + [item(1110), item(950), item(840)])
        var game = Relay(board: b)
        for entry in hidden {
            let p = entry.frame.center
            XCTAssertNil(b.station(at: p))
            game.press(p)
            game.release(p, now: 0.02, artwork: artwork)
            XCTAssertNil(game.round)
        }
    }

    func testSameSlotClickLaunchesOnlyOnceAndKeepsOriginalMark() throws {
        let b = board()
        var game = Relay(board: b, breed: 3)
        let mark = b.stations[1]
        let p = mark.frame.center
        let other = b.stations[2].frame.center
        game.point(p)
        XCTAssertEqual(game.hover, mark)
        game.release(p, now: 0, artwork: artwork)
        XCTAssertNil(game.round)
        game.press(p)
        game.press(other)
        let nearby = CGPoint(x: p.x+2, y: p.y-1)
        game.drag(nearby)
        XCTAssertEqual(game.pressed, mark)
        game.release(nearby, now: 1, artwork: artwork)
        let round = try XCTUnwrap(game.round)
        XCTAssertEqual(round.target.mark, mark)
        XCTAssertEqual(round.trip.goal, p)
        XCTAssertFalse(game.waiting)
        XCTAssertNil(game.pressed)
        game.press(other)
        game.release(other, now: 1.1, artwork: artwork)
        XCTAssertEqual(game.round?.start, 1)
        XCTAssertEqual(game.round?.target.mark, mark)
        XCTAssertEqual(game.breed, 3)
    }

    func testLeavingSlotCancelsEvenAfterReturningAndNewClickWorks() {
        let b = board()
        let mark = b.stations[0]
        let p = mark.frame.center
        let other = b.stations[1].frame.center
        let gap = CGPoint(x: p.x+15, y: p.y)
        for outside in [gap, other, CGPoint(x: p.x, y: 24), CGPoint(x: p.x, y: -1)] {
            var game = Relay(board: b)
            // A fast flick can deliver mouse-up without any drag events.
            game.press(p)
            game.release(outside, now: 0.1, artwork: artwork)
            XCTAssertNil(game.round)
            XCTAssertNil(game.pressed)
            game.press(p)
            game.drag(outside)
            game.drag(p)
            XCTAssertNil(game.pressed)
            game.release(p, now: 0.2) { mark in
                XCTFail("Cancelled gesture requested artwork")
                return self.artwork(mark)
            }
            XCTAssertTrue(game.waiting)
            game.press(other)
            game.release(other, now: 0.3, artwork: artwork)
            XCTAssertEqual(game.round?.target.mark, b.stations[1])
        }
    }

    func testWaitingDogFitsInTheKennelAndReducedMotionKeepsItStill() {
        for n in [24.0,32.0,38.0,44.0] {
            let control = CGRect(x:1100,y:0,width:n,height:24)
            let b = RelayBoard(BarMap(control:control,entries:[item(980)]),width:1200,notch:nil)
            let game = Relay(board:b)
            XCTAssertTrue(control.contains(b.home))
            for time in [0.08,0.26,1.2] {
                let frame = game.waitingFrame(at:time,reduced:false)
                XCTAssertTrue(control.contains(centered(frame.center,frame.height)))
                XCTAssertTrue(frame.portrait)
                let still = game.waitingFrame(at:time,reduced:true)
                XCTAssertEqual(still.center,b.porch)
                XCTAssertEqual(still.jaw,0)
                XCTAssertEqual(still.phase,0)
            }
        }
    }

    func testNearAndFarTripsAreSymmetricAndReachBothEndpoints() throws {
        let control = 588
        var previousOutbound = 0.0, previousReturn = 0.0
        for distance in [32,420] {
            let b = board([item(control-distance),item(control+distance)],control:CGFloat(control))
            let left = RelayRound(target:artwork(b.stations[0]),start:2,board:b)
            let right = RelayRound(target:artwork(b.stations[1]),start:2,board:b)
            XCTAssertEqual(left.trip.arrive,right.trip.arrive,accuracy:0.001)
            XCTAssertEqual(left.trip.delivered,right.trip.delivered,accuracy:0.001)
            XCTAssertEqual(left.trip.contact+right.trip.contact,2*b.home.x,accuracy:0.001)
            for round in [left,right] {
                let trip = round.trip
                XCTAssertEqual(trip.home,b.home)
                XCTAssertEqual(trip.goal,round.target.mark.frame.center)
                XCTAssertGreaterThan(trip.arrive-trip.depart,max(0.6,previousOutbound))
                XCTAssertGreaterThan(trip.delivered-trip.turn,max(0.6,previousReturn))
                XCTAssertGreaterThan(trip.turn,trip.rip)
                XCTAssertGreaterThan(round.end,trip.delivered)
                XCTAssertNil(round.frame(at:round.start))
                XCTAssertEqual(round.frame(at:trip.depart)?.center,b.porch)
                let bite = try XCTUnwrap(round.frame(at:trip.arrive))
                XCTAssertEqual(bite.center.x,trip.contact,accuracy:0.001)
                let home = try XCTUnwrap(round.frame(at:trip.delivered))
                XCTAssertEqual(home.center.x,b.home.x,accuracy:0.001)
                XCTAssertEqual(home.center.y,b.home.y,accuracy:0.001)
                XCTAssertEqual(round.frame(at:round.end)?.height,0)
            }
            previousOutbound = left.trip.arrive-left.trip.depart
            previousReturn = left.trip.delivered-left.trip.turn
        }
        XCTAssertEqual(FetchTrip.pace(-0.2),0)
        XCTAssertEqual(FetchTrip.pace(1.2),1)
        XCTAssertEqual(FetchTrip.pace(0.5),0.5,accuracy:0.001)
        XCTAssertLessThan(FetchTrip.pace(0.1),0.1)
        XCTAssertGreaterThan(FetchTrip.pace(0.9),0.9)
    }

    func testDogKeepsGripWhileShakingBothWaysThenCarriesTheIconHome() throws {
        let b = board()
        let round = RelayRound(target:artwork(b.stations[1]),start:2,board:b)
        let trip = round.trip
        XCTAssertEqual(round.bite(at:trip.arrive),0)
        XCTAssertEqual(round.tension(at:trip.rip),1)
        XCTAssertEqual(round.stage(at:trip.rip-0.001,reduced:false),.biting)
        XCTAssertEqual(round.stage(at:trip.rip,reduced:false),.carrying)
        XCTAssertEqual(round.frame(at:trip.rip)?.parcel,1)
        XCTAssertEqual(round.stage(at:trip.turn,reduced:false),.carrying)
        let shakes = try stride(from:trip.arrive,through:trip.rip,by:0.02).map { t in
            let frame = try XCTUnwrap(round.frame(at:t))
            XCTAssertEqual(frame.center.x,trip.contact+trip.side*round.pull(at:t),accuracy:0.001)
            return frame.shake
        }
        XCTAssertTrue(shakes.contains { $0 > 0.85 })
        XCTAssertTrue(shakes.contains { $0 < -0.85 })
        let carry = try XCTUnwrap(round.frame(at:(trip.turn+trip.delivered)/2))
        XCTAssertEqual(carry.pose,.carry)
        XCTAssertEqual(carry.parcel,1)
        XCTAssertEqual(carry.right,trip.home.x > carry.center.x)
    }

    func testRecallStartsAtCurrentFrameFromPorchThroughDelivery() throws {
        let b = board()
        let p = b.stations[0].frame.center
        var game = Relay(board:b,breed:3)
        game.press(p)
        game.release(p,now:1,artwork:artwork)
        let round = try XCTUnwrap(game.round)
        let trip = round.trip
        let shake = trip.arrive+(trip.rip-trip.arrive)*0.44
        let pivot = trip.rip+0.33
        XCTAssertGreaterThan(abs(try XCTUnwrap(round.frame(at:shake)).shake),0.85)
        XCTAssertNotNil(round.frame(at:pivot)?.pivot)
        let times = [round.start+0.08,trip.depart,(trip.depart+trip.arrive)/2,
                     trip.arrive,shake,trip.rip,pivot,trip.turn,(trip.turn+trip.delivered)/2]
        for t in times {
            let source = round.frame(at:t) ?? game.waitingFrame(at:t,reduced:false)
            try checkRecall(game, at:t, from:source)
        }
        var waiting = Relay(board:b,breed:3)
        waiting.press(p)
        try checkRecall(waiting, at:0.08, from:waiting.waitingFrame(at:0.08,reduced:false))
    }

    private func checkRecall(_ original: Relay, at t: Double, from source: FetchFrame) throws {
        var game = original
        game.callHome(at:t)
        XCTAssertNil(game.round)
        XCTAssertNil(game.pressed)
        XCTAssertNil(game.hover)
        XCTAssertFalse(game.waiting)
        let recall = try XCTUnwrap(game.recall)
        let first = recall.frame(at:t)
        XCTAssertEqual(first.center,source.center)
        XCTAssertEqual(first.height,source.height)
        XCTAssertEqual(first.phase,source.phase)
        XCTAssertEqual(recall.origin.pose,source.pose)
        XCTAssertEqual(recall.origin.shake,source.shake)
        XCTAssertEqual(recall.origin.pivot,source.pivot)
        XCTAssertEqual(recall.origin.parcel,source.parcel)
        XCTAssertGreaterThan(recall.end,t)
        let home = game.board.home
        let distance = abs(home.x-source.center.x)
        let next = recall.frame(at:t+1.0/60)
        if distance > 1 {
            XCTAssertLessThan(abs(home.x-next.center.x),distance)
            XCTAssertEqual(next.right,home.x > source.center.x)
        } else {
            XCTAssertLessThan(next.height,source.height)
        }
        let midway = (t+recall.end)/2
        XCTAssertGreaterThan(recall.frame(at:midway).height,0)
        let other = game.board.stations[1].frame.center
        game.press(other)
        game.release(other,now:midway,artwork:artwork)
        game.callHome(at:midway)
        XCTAssertNil(game.round)
        XCTAssertNil(game.pressed)
        XCTAssertEqual(game.recall?.end,recall.end)
        let last = recall.frame(at:recall.end)
        XCTAssertEqual(last.center.x,home.x,accuracy:0.001)
        XCTAssertTrue(game.board.control.contains(last.center))
        XCTAssertEqual(last.height,0,accuracy:0.001)
    }

    func testUnrelatedChangesAreHarmlessButAReplacedTargetIsNot() {
        let b = board([item(900),item(935)])
        let mark = b.stations[1]
        XCTAssertTrue(board([item(850),item(935)]).preserves(mark,from:b))
        XCTAssertFalse(board([item(850),item(937)]).preserves(mark,from:b))
        XCTAssertFalse(board([item(935,protected:true)]).preserves(mark,from:b))
        XCTAssertFalse(board([item(935)],control:1140).preserves(mark,from:b))
    }

    // Wide bars used to grow a line of instructions in the free strip.
    // The same empty pixels must remain transparent at every stage.
    @MainActor
    func testFreeMenuBarSpaceStaysTransparentForTheWholeRun() async throws {
        let b = board([item(975),item(1010),item(1045)])
        let ctx = try XCTUnwrap(CGContext(data:nil,width:1200,height:24,bitsPerComponent:8,
            bytesPerRow:1200*4,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.translateBy(x:0,y:24)
        ctx.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
        let bytes = try XCTUnwrap(ctx.data).assumingMemoryBound(to:UInt8.self)
        var game = Relay(board:b,breed:3)
        func check(_ t: Double, reduced: Bool = false, line: UInt = #line) {
            ctx.clear(b.lane)
            RelayArt.draw(game,at:t,reduced:reduced)
            var leftmost = 1200
            for y in 0..<24 {
                for x in 0..<leftmost where bytes[(y*1200+x)*4+3] > 0 {
                    leftmost = x
                    break
                }
            }
            XCTAssertGreaterThan(leftmost,880,line:line)
            XCTAssertLessThan(leftmost,1200,line:line)
        }
        check(0)
        game.point(b.control.center)
        check(0.1)
        let p = b.stations[0].frame.center
        game.press(p)
        check(0.3)
        game.drag(CGPoint(x:1050,y:56))
        check(0.4)
        game.press(p)
        game.release(p,now:1,artwork:artwork)
        let trip = try XCTUnwrap(game.round).trip
        check(1.2,reduced:true)
        check((trip.depart+trip.arrive)/2)
        // Once the dog has left, the native house should have no overlay.
        let kennel = Int(b.control.minX)..<Int(b.control.maxX)
        for y in 0..<24 {
            XCTAssertTrue(kennel.allSatisfy { x in bytes[(y*1200+x)*4+3] == 0 })
        }
        check(trip.rip+0.1)
        let returning = (trip.turn+trip.delivered)/2
        check(returning)
        game.callHome(at:returning)
        check((returning + (try XCTUnwrap(game.recall)).end)/2)
    }
}
