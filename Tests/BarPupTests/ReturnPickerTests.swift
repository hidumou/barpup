import XCTest
@testable import BarPup

final class ReturnPickerTests: XCTestCase {
    func testNewestIconAlignedWithKennelAndNoScreenOverflow() {
        for x in [0,95,540,1070,1176] {
            let control = CGRect(x:x,y:0,width:24,height:24)
            for count in [2,7,13,60] {
                let row = ReturnStrip(count:count,control:control,screenWidth:1200)
                XCTAssertGreaterThan(row.frame.minY,control.maxY)
                XCTAssertGreaterThanOrEqual(row.frame.minX,0)
                XCTAssertLessThanOrEqual(row.frame.maxX,1200)
                let first = row.cell(0).offsetBy(dx:row.frame.minX-row.initialOffset,dy:row.frame.minY)
                XCTAssertTrue(row.frame.contains(first))
                XCTAssertTrue(first.contains(CGPoint(x:control.midX,y:row.frame.midY)))
                XCTAssertFalse(first.intersects(row.cell(1).offsetBy(dx:row.frame.minX-row.initialOffset,dy:row.frame.minY)))
                XCTAssertEqual(row.width > row.frame.width,count > 8)
            }
        }
    }

    func testTrackpadAndMouseBothReachOldestAndClampAtEitherEnd() {
        for x in [80,1030] {
            let row = ReturnStrip(count:20,control:CGRect(x:x,y:0,width:24,height:24),screenWidth:1200)
            let horizontal = CGPoint(x:row.newestOnRight ? 2000 : -2000,y:2)
            let end = row.scrolled(from:row.initialOffset,by:horizontal)
            XCTAssertEqual(row.scrolled(from:row.initialOffset,by:CGPoint(x:0,y:-2000)),end)
            XCTAssertTrue(CGRect(origin:.zero,size:row.frame.size).contains(row.cell(19).offsetBy(dx:-end,dy:0)))
            XCTAssertEqual(row.scrolled(from:end,by:horizontal),end)
            XCTAssertEqual(row.scrolled(from:end,by:CGPoint(x:0,y:2000)),row.initialOffset)
        }
    }
}
