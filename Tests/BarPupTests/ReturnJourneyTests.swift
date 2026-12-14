import AppKit
import XCTest
@testable import BarPup

final class ReturnJourneyTests: XCTestCase {
    private func journey(x: CGFloat) -> ReturnJourney {
        let item = BarEntry(id:42,name:"Parcel",icon:NSImage(size:CGSize(width:16,height:16)),
                            protected:false,frame:CGRect(x:x-12,y:0,width:24,height:24),pid:88)
        let map = BarMap(control:CGRect(x:588,y:0,width:24,height:24),entries:[])
        let board = RelayBoard(map,width:1200,notch:nil)
        let other = BarEntry.Identity(window:46,pid:88)
        return ReturnJourney(item:item,breed:4,board:board,destination:x,siblings:[other],start:2)
    }

    func testDeliveryBringsOnlyTheRequestedIconAndDoesNotDropItOnCancel() throws {
        for x in [CGFloat(90),490,710,1110] {
            var trip = journey(x:x)
            XCTAssertEqual(trip.siblings,[BarEntry.Identity(window:46,pid:88)])
            XCTAssertEqual(trip.frame(at:trip.start).center,trip.board.home)
            let t = (trip.start+trip.arrival)/2
            let before = trip.frame(at:t)
            XCTAssertEqual(before.right,x > trip.board.home.x)
            XCTAssertEqual(before.parcel,1)
            trip.cancel(at:t)
            XCTAssertEqual(before.center,trip.frame(at:t).center)
            XCTAssertEqual(before.height,trip.frame(at:t).height,accuracy:0.01)
            let end = try XCTUnwrap(trip.end)
            trip.cancel(at:t+0.1)
            XCTAssertEqual(trip.end,end)
            let mid = trip.frame(at:(end+t)/2)
            XCTAssertEqual(mid.parcel,1)
            XCTAssertLessThan(abs(mid.center.x-trip.board.home.x),abs(before.center.x-trip.board.home.x))
            XCTAssertEqual(trip.frame(at:end).height,0,accuracy:0.01)
        }
    }

    func testWaitsForNativeHandoffAndReturnsEmptyFromActualSlot() throws {
        var trip = journey(x:220)
        XCTAssertGreaterThan(trip.arrival,journey(x:410).arrival)
        trip.handOff()
        trip.cancel(at:trip.arrival)
        XCTAssertNil(trip.end)
        XCTAssertEqual(trip.frame(at:trip.arrival+2).parcel,1)
        let t = trip.arrival+2.1
        let actual = CGPoint(x:237,y:12)
        trip.delivered(at:t,to:actual)
        let first = trip.frame(at:t)
        XCTAssertEqual(first.center.x,actual.x+trip.height*1.04,accuracy:0.01)
        XCTAssertEqual(first.parcel,0)
        let end = try XCTUnwrap(trip.end)
        let mid = trip.frame(at:(end+t)/2)
        XCTAssertEqual(mid.parcel,0)
        XCTAssertTrue(mid.right)
        XCTAssertEqual(trip.frame(at:end).center.x,trip.board.home.x,accuracy:0.01)
    }
}
