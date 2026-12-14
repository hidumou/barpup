import AppKit
import XCTest
@testable import BarPup

final class BarTests: XCTestCase {
    func testRejectsSecondaryScreenCopiesAndPanels() {
        let main = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let original = CGRect(x: 1650, y: 0, width: 38, height: 24)
        XCTAssertTrue(BarLayout.isItem(original, in: main, height: 24))
        XCTAssertFalse(BarLayout.isItem(original.offsetBy(dx: -2560, dy: 0), in: main, height: 24))
        XCTAssertFalse(BarLayout.isItem(original.offsetBy(dx: 0, dy: 24), in: main, height: 24))
        XCTAssertFalse(BarLayout.isItem(CGRect(x: 900, y: 0, width: 400, height: 320), in: main, height: 24))
        XCTAssertFalse(BarLayout.isItem(CGRect(x: 2560, y: 0, width: 32, height: 24), in: main, height: 24))
    }

    func testSecondarySelectionNeedsUniqueSameOwnerWidthAndRightOffset() {
        let primary = CGRect(x:0,y:0,width:2560,height:1440)
        let display = CGRect(x:-1440,y:0,width:1440,height:2560)
        let copy = CGRect(x:-340,y:0,width:40,height:24)
        let original = copy.offsetBy(dx:2560,dy:0)
        let valid = (id:UInt32(15),pid:pid_t(22),frame:original)
        let other = (id:UInt32(16),pid:pid_t(22),frame:original.offsetBy(dx:-40,dy:0))
        let wrongOwner = (id:UInt32(17),pid:pid_t(23),frame:original)
        let narrow = (id:UInt32(18),pid:pid_t(22),frame:CGRect(x:2230,y:0,width:30,height:24))
        let hidden = (id:UInt32(19),pid:pid_t(22),frame:original.offsetBy(dx:0,dy:-24))
        let invalid = [other,wrongOwner,narrow,hidden]
        XCTAssertEqual(BarLayout.primaryWindow(for:copy,pid:22,display:display,
            primary:primary,candidates:invalid+[valid]),valid.id)
        XCTAssertNil(BarLayout.primaryWindow(for:copy,pid:22,display:display,
            primary:primary,candidates:invalid))
        XCTAssertNil(BarLayout.primaryWindow(for:copy,pid:22,display:display,
            primary:primary,candidates:[valid,(id:20,pid:22,frame:original)]))
    }

    func testProjectionOnlyForFullyParkedRowOnSameDisplay() {
        let display = CGRect(x:-1440,y:80,width:1440,height:2560)
        let parked = CGRect(x:-340,y:56,width:40,height:24)
        XCTAssertEqual(BarLayout.parkedFrame(parked,in:display),parked.offsetBy(dx:0,dy:24))
        XCTAssertNil(BarLayout.parkedFrame(parked.offsetBy(dx:0,dy:8),in:display))
        XCTAssertNil(BarLayout.parkedFrame(parked.offsetBy(dx:1440,dy:0),in:display))
        XCTAssertNil(BarLayout.parkedFrame(parked.offsetBy(dx:0,dy:24),in:display))
    }

    func testProtectsBarPupByBundleIdentity() {
        XCTAssertTrue(BarLayout.protected(bundle: "io.github.hidumou.BarPup", name: "Kennel"))
        XCTAssertFalse(BarLayout.protected(bundle: "com.example.bar", name: "BarPup"))
    }

    func testUnknownSystemAndSurgeProtected() {
        XCTAssertTrue(BarLayout.protected(bundle: nil, name: "App"))
        XCTAssertTrue(BarLayout.protected(bundle: "com.example", name: ""))
        XCTAssertTrue(BarLayout.protected(bundle: "com.apple.controlcenter", name: "控制中心"))
        XCTAssertTrue(BarLayout.protected(bundle: "com.nssurge.surge-mac", name: "Main"))
        XCTAssertTrue(BarLayout.protected(bundle: "com.example", name: "Surge 5"))
        XCTAssertFalse(BarLayout.protected(bundle: "com.example", name: "Menu"))
    }

    func testHiddenPrimaryMappingRequiresUniqueMatchingTopRowAndExcludesCopy() {
        let primary = CGRect(x:0,y:0,width:1920,height:1080)
        let display = CGRect(x:1920,y:0,width:1280,height:720)
        let copy = CGRect(x:3000,y:0,width:34,height:24)
        let parked = CGRect(x:1720,y:-24,width:34,height:24)
        func match(_ candidates: [(UInt32,pid_t,CGRect)]) -> UInt32? {
            BarLayout.primaryWindow(for:copy,pid:44,display:display,primary:primary,
                                    candidates:candidates,hiddenFallback:true,excluding:9)
        }
        XCTAssertEqual(match([(1,44,parked)]),1)
        XCTAssertEqual(match([(2,44,parked.offsetBy(dx:0,dy:24))]),2)
        XCTAssertNil(match([(1,44,parked),(2,44,parked)]))
        XCTAssertNil(match([(9,44,parked),(3,45,parked),(4,44,parked.offsetBy(dx:1,dy:0)),
                            (5,44,parked.offsetBy(dx:0,dy:12)),(6,44,parked.offsetBy(dx:0,dy:-24)),
                            (7,44,CGRect(x:1720,y:-28,width:34,height:28)),
                            (8,44,CGRect(x:1721,y:-24,width:33,height:24))]))
    }

    private func item(_ id: UInt32, pid: pid_t = 17, x: CGFloat, primary: UInt32? = nil,
                      width: CGFloat = 32, protected: Bool = false) -> BarEntry {
        BarEntry(id:id,name:"Test",icon:NSImage(size:NSSize(width:16,height:16)),protected:protected,
                 frame:CGRect(x:x,y:0,width:width,height:24),pid:pid,primaryWindow:primary)
    }

    private func row(_ items: [BarEntry]) -> BarMap {
        BarMap(control:CGRect(x:540,y:0,width:36,height:24),entries:items)
    }

    func testContinuousSelectionExcludesOnlyHiddenWindowsAndPreservesOrder() {
        let a = item(1,x:400)
        let b = item(2,x:432)
        let c = item(3,x:464)
        let original = row([a,b,c])
        XCTAssertTrue(original.accepts([b],excluding:[]))
        let visible = original.excluding([b.identity])
        XCTAssertEqual(visible.entries.map(\.identity),[a.identity,c.identity])
        XCTAssertEqual(visible.entries.map(\.frame),[a.frame,c.frame])
        XCTAssertTrue(original.accepts([c,a],excluding:[b.identity]))
        XCTAssertFalse(original.accepts([c,b],excluding:[b.identity]))
        XCTAssertFalse(original.accepts([a,a],excluding:[]))
        XCTAssertFalse(original.accepts([],excluding:[]))
        XCTAssertEqual(original.slot(for:b.identity)?.frame,b.frame)
    }

    func testReflowLooksUpCurrentFrameAndNeverMasksStaleOrProtectedLocations() {
        let a = item(1,x:400)
        let b = item(2,x:432)
        let shifted = item(2,x:462)
        let map = row([a,shifted])
        XCTAssertFalse(map.accepts([a,b],excluding:[]))
        XCTAssertEqual(map.slot(for:b.identity)?.frame,shifted.frame)
        for invalid in [item(2,pid:99,x:432),item(2,x:432,protected:true),
                        item(2,x:431),item(2,x:432,width:80),item(2,x:532)] {
            let current = row([a,invalid])
            XCTAssertFalse(current.accepts([a,b],excluding:[]))
            XCTAssertNil(current.slot(for:b.identity))
        }
        let replacement = item(2,pid:99,x:432)
        XCTAssertEqual(row([replacement]).excluding([b.identity]).entries.first?.identity,replacement.identity)
        let collision = row([a,item(2,x:431)])
        XCTAssertTrue(collision.excluding([b.identity]).entries.isEmpty)
    }

    func testSecondaryDisplayRequiresBothLocalAndPrimaryIdentity() {
        let copy = item(9,x:312,primary:3)
        let sameApp = item(10,x:344,primary:4)
        let current = row([copy,sameApp])
        XCTAssertTrue(current.accepts([sameApp,copy],excluding:[]))
        XCTAssertEqual(current.slot(for:copy.storageIdentity)?.identity,copy.identity)
        XCTAssertNil(current.slot(for:copy.identity))
        XCTAssertFalse(current.accepts([item(11,x:312,primary:3)],excluding:[]))
        XCTAssertFalse(current.accepts([item(9,x:312,primary:4)],excluding:[]))
        XCTAssertEqual(current.excluding([copy.storageIdentity]).entries.map(\.identity),[sameApp.identity])
        XCTAssertNil(row([copy,item(11,x:344,primary:3)]).slot(for:copy.storageIdentity))
    }
}
