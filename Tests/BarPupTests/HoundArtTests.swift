import AppKit
import XCTest
@testable import BarPup

final class HoundArtTests: XCTestCase {
    @MainActor
    private func render(_ draw: () -> Void) throws -> Data {
        let context = try XCTUnwrap(CGContext(data:nil,width:64,height:40,bitsPerComponent:8,
            bytesPerRow:64*4,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x:32,y:20)
        context.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:true)
        draw()
        return Data(bytes:try XCTUnwrap(context.data),count:64*40*4)
    }

    // A non-square window with a deliberately off-centre, padded glyph.
    @MainActor
    private func statusIcon() throws -> NSImage {
        let bitmap = try XCTUnwrap(CGContext(data:nil,width:64,height:48,bitsPerComponent:8,
            bytesPerRow:64*4,space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.setFillColor(red:0,green:1,blue:1,alpha:1)
        bitmap.fill(CGRect(x:8,y:8,width:32,height:32))
        bitmap.clear(CGRect(x:16,y:16,width:16,height:16))
        return NSImage(cgImage:try XCTUnwrap(bitmap.makeImage()),size:CGSize(width:32,height:24))
    }

    @MainActor
    func testReducedMotionKeepsTheOriginalStatusImageAndItsPadding() async throws {
        let icon = try statusIcon()
        let frame = CGRect(x:-12,y:-12,width:32,height:24)
        let original = try render { stamp(icon,in:frame) }
        let painted = (0..<64*40).filter { original[$0*4+3] > 0 }
        XCTAssertEqual(painted.count,16*16-8*8)
        XCTAssertTrue(painted.allSatisfy { (24..<40).contains($0%64) && (12..<28).contains($0/64) })
        for hover in [false,true] {
            let still = try render {
                RelayArt.wiggle(icon,in:frame,index:4,elapsed:2.8,hovered:hover,reduced:true)
            }
            XCTAssertEqual(still,original)
        }
    }

    @MainActor
    func testWaitingIconsWiggleOutOfPhaseWithSlightlyStrongerHover() async throws {
        let icon = try statusIcon()
        let frame = CGRect(x:-12,y:-12,width:32,height:24)
        let original = try render { stamp(icon,in:frame) }
        func sample(_ index: Int, _ time: Double, hovered: Bool = false) throws -> Data {
            try render {
                RelayArt.wiggle(icon,in:frame,index:index,elapsed:time,hovered:hovered,reduced:false)
            }
        }
        func changedPixels(_ data: Data) -> Int {
            stride(from:3,to:data.count,by:4).filter { original[$0] != data[$0] }.count
        }
        var idle = 0, hover = 0, distinct = 0
        for tick in 0..<24 {
            let time = Double(tick)/60
            let a = try sample(0,time)
            let b = try sample(1,time)
            let focused = try sample(0,time,hovered:true)
            if a != b { distinct += 1 }
            idle += changedPixels(a)
            hover += changedPixels(focused)
            for pixel in 0..<64*40 where focused[pixel*4+3] > 0 {
                XCTAssertTrue((22..<42).contains(pixel%64) && (10..<30).contains(pixel/64))
            }
        }
        XCTAssertGreaterThan(distinct,12)
        XCTAssertGreaterThan(idle,0)
        XCTAssertGreaterThan(hover,idle)
    }

    @MainActor
    func testWaitingDogBarksWithoutDrawingOverTheTarget() async throws {
        let frame = CGRect(x:0,y:0,width:24,height:24)
        let entry = BarEntry(id:3,name:"Test",icon:try statusIcon(),
                             protected:false,frame:frame,pid:42)
        let map = BarMap(control:frame.offsetBy(dx:40,dy:0),entries:[entry])
        var game = Relay(board:RelayBoard(map,width:64,notch:nil),breed:3)
        game.point(frame.center)
        func sample(_ reduced: Bool) throws -> Data {
            try render {
                NSGraphicsContext.current?.cgContext.translateBy(x:-32,y:-12)
                RelayArt.draw(game,at:0.08,reduced:reduced)
            }
        }
        let barking = try sample(false)
        let still = try sample(true)
        XCTAssertNotEqual(barking,still)
        for y in 0..<40 {
            for x in 0..<24 {
                XCTAssertEqual(barking[(y*64+x)*4+3],0)
                XCTAssertEqual(still[(y*64+x)*4+3],0)
            }
        }
    }

    // One pixel per sprite cell. Compare the real mouth opening with the
    // offset used to place the icon, including when facing left.
    @MainActor
    private func sprite(_ breed: Int, shake: Double, right: Bool = true,
                        pose: HoundArt.Pose = .bite) throws -> Data {
        try render {
            HoundArt.dog(breed,center:.zero,height:25,right:right,pose:pose,phase:0.12,
                         jaw:1,strain:1,shake:shake)
        }
    }

    @MainActor
    func testWaitingPortraitsBarkWithinTheirOwnTenPointRetinaSlot() async throws {
        var portraits = Set<Data>()
        for breed in 0..<6 {
            let idle = try render { HoundArt.pup(breed,center:.zero,height:20,phase:0,jaw:0) }
            let bark = try render { HoundArt.pup(breed,center:.zero,height:20,phase:0,jaw:1) }
            XCTAssertNotEqual(idle,bark)
            portraits.insert(bark)
            for pixel in 0..<(64*40) where bark[pixel*4+3] > 0 {
                XCTAssertTrue((22..<42).contains(pixel%64) && (10..<30).contains(pixel/64))
            }
        }
        XCTAssertEqual(portraits.count,6)
    }

    @MainActor
    func testShakeKeepsTheTargetBetweenTheTeethInBothDirections() async throws {
        for right in [true,false] {
            for shake in [-2.0,-1,-0.5,0,0.5,1,2] {
                let data = try sprite(3,shake:shake,right:right)
                let offset = HoundArt.muzzleOffset(height:25,shake:shake)
                XCTAssertEqual(offset,min(4,max(-4,4*shake)))
                func alpha(_ y: Int) -> UInt8 {
                    let x = right ? 32+19 : 32-20
                    return data[((20+Int(offset)+y)*64+x)*4+3]
                }
                XCTAssertEqual(alpha(0),0)
                XCTAssertEqual(alpha(-5),255)
                XCTAssertEqual(alpha(5),255)
            }
        }
    }

    @MainActor
    func testHeadMovesWhileHindLegsAndTailStayPlanted() async throws {
        for breed in 0..<6 {
            let up = try sprite(breed,shake:-1)
            let down = try sprite(breed,shake:1)
            XCTAssertNotEqual(up,down)
            for row in 0..<40 {
                let start = row*64*4
                let hindquarters = start..<(start+22*4)
                XCTAssertEqual(up[hindquarters],down[hindquarters])
            }
        }
    }

    @MainActor
    func testSixDistinctCoatsAcrossEveryPoseAndIndexWrap() async throws {
        for pose: HoundArt.Pose in [.run,.wait,.bite,.carry,.tug,.leap] {
            let dogs = try (0..<6).map { try sprite($0,shake:1,pose:pose) }
            XCTAssertEqual(Set(dogs).count,6)
            XCTAssertEqual(try sprite(-1,shake:1,pose:pose),dogs[5])
            XCTAssertEqual(try sprite(6,shake:1,pose:pose),dogs[0])
        }
    }
}
