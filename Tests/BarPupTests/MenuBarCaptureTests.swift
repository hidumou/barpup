import AppKit
import XCTest
@testable import BarPup

final class MenuBarCaptureTests: XCTestCase {
    private func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    @MainActor
    func testWindowCropPreservesActualColorBadgeHoleAndRetinaScale() async throws {
        let source = try bitmap(72,48)
        let bytes = try XCTUnwrap(source.data).assumingMemoryBound(to:UInt8.self)
        let points = CGSize(width:36,height:24)
        XCTAssertNil(MenuBarCapture.glyph(try XCTUnwrap(source.makeImage()),points:points))
        for y in 5..<29 {
            for x in 11..<49 where x < 22 || x >= 28 || y < 14 || y >= 22 {
                let i = (y*72+x)*4
                bytes[i] = 255
                bytes[i+1] = x < 41 ? 255 : 0
                bytes[i+2] = x < 41 ? 255 : 0
                bytes[i+3] = 255
            }
        }
        let edge = (5*72+11)*4
        for c in 0..<4 { bytes[edge+c] = 31 }
        let glyph = try XCTUnwrap(MenuBarCapture.glyph(try XCTUnwrap(source.makeImage()),points:points))
        XCTAssertFalse(glyph.isTemplate)
        XCTAssertEqual(glyph.size,CGSize(width:19,height:12))
        let ink = try XCTUnwrap(glyph.cgImage(forProposedRect:nil,context:nil,hints:nil))
        XCTAssertEqual(ink.width,38)
        XCTAssertEqual(ink.height,24)
        let out = try bitmap(38,24)
        out.draw(ink,in:CGRect(x:0,y:0,width:38,height:24))
        let result = try XCTUnwrap(out.data).assumingMemoryBound(to:UInt8.self)
        for y in 0..<24 {
            XCTAssertEqual(memcmp(result+y*38*4,bytes+((y+5)*72+11)*4,38*4),0)
        }
        source.setFillColor(gray:0.5,alpha:1)
        source.fill(CGRect(x:0,y:0,width:72,height:48))
        XCTAssertNil(MenuBarCapture.glyph(try XCTUnwrap(source.makeImage()),points:points))
    }

    @MainActor
    func testDrawingOnlyEmptySlotsLeavesNeighboursUntouched() async throws {
        let region = CGRect(x:20,y:0,width:120,height:24)
        let slot = CGRect(x:82,y:0,width:24,height:24)
        let source = try bitmap(120,24)
        source.setFillColor(red:0,green:0,blue:1,alpha:1)
        source.fill(CGRect(origin:.zero,size:region.size))
        source.setFillColor(gray:1,alpha:1)
        source.fill(CGRect(x:12,y:5,width:10,height:14))
        let strip = BarStrip(screenFrame:CGRect(x:0,y:0,width:200,height:160),region:region,
                            image:NSImage(cgImage:try XCTUnwrap(source.makeImage()),size:region.size))
        let stage = try bitmap(200,24)
        stage.translateBy(x:0,y:24)
        stage.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:stage,flipped:true)
        let row = try XCTUnwrap(stage.data).assumingMemoryBound(to:UInt8.self)+12*200*4
        func pixel(_ x: Int) -> [UInt8] { Array(UnsafeBufferPointer(start:row+x*4,count:4)) }
        let clear: [UInt8] = [0,0,0,0], blue: [UInt8] = [0,0,255,255]
        strip.draw(only:[slot])
        XCTAssertEqual(pixel(81),clear)
        XCTAssertEqual(pixel(82),blue)
        XCTAssertEqual(pixel(105),blue)
        XCTAssertEqual(pixel(106),clear)
        XCTAssertEqual(pixel(35),clear)
        XCTAssertEqual(pixel(19),clear)
        XCTAssertEqual(pixel(140),clear)
    }

    @MainActor
    func testTileCopiesTopLeftLocalPixelsAtEachDisplaysScale() async throws {
        let screen = CGRect(x:-1440,y:-1120,width:1440,height:2560)
        let region = CGRect(x:130,y:1,width:96,height:22)
        let frame = CGRect(x:153,y:3,width:24,height:13)
        for scale in [1,2] {
            let source = try bitmap(96*scale,22*scale)
            let bytes = try XCTUnwrap(source.data).assumingMemoryBound(to:UInt8.self)
            for y in 0..<source.height {
                for x in 0..<source.width {
                    let i = y*source.bytesPerRow+x*4
                    bytes[i] = UInt8(x)
                    bytes[i+1] = UInt8(y)
                    bytes[i+2] = 87
                    bytes[i+3] = 255
                }
            }
            let original = try XCTUnwrap(source.makeImage())
            let strip = BarStrip(screenFrame:screen,region:region,image:NSImage(cgImage:original,size:region.size))
            let tile = try XCTUnwrap(strip.tile(for:frame))
            let result = try XCTUnwrap(tile.cgImage(forProposedRect:nil,context:nil,hints:nil))
            XCTAssertEqual(tile.size,frame.size)
            XCTAssertEqual(result.width,24*scale)
            XCTAssertEqual(result.height,13*scale)
            XCTAssertEqual(result.colorSpace?.name as String?,original.colorSpace?.name as String?)
            XCTAssertLessThan(result.bytesPerRow,source.bytesPerRow)
            let out = try bitmap(result.width,result.height)
            out.draw(result,in:CGRect(x:0,y:0,width:result.width,height:result.height))
            let copied = try XCTUnwrap(out.data).assumingMemoryBound(to:UInt8.self)
            for y in 0..<result.height {
                let offset = (y+2*scale)*source.bytesPerRow+23*scale*4
                XCTAssertEqual(memcmp(copied+y*out.bytesPerRow,bytes+offset,result.width*4),0)
            }
            XCTAssertNotNil(strip.tile(for:region))
            for invalid in [CGRect.zero,CGRect.null,CGRect.infinite,
                            region.offsetBy(dx:-0.5,dy:0),region.offsetBy(dx:0,dy:-0.5),
                            region.offsetBy(dx:0.5,dy:0),region.offsetBy(dx:0,dy:0.5),
                            CGRect(x:140,y:3,width:0.01,height:20)] {
                XCTAssertNil(strip.tile(for:invalid))
            }
        }
    }

    @MainActor
    func testRetinaHalfPointEdgesDoNotBleedAcrossSlots() async throws {
        let source = try bitmap(88,48)
        let region = CGRect(x:10,y:0,width:44,height:24)
        let strip = BarStrip(screenFrame:CGRect(x:0,y:0,width:200,height:160),region:region,
                             image:NSImage(cgImage:try XCTUnwrap(source.makeImage()),size:region.size))
        for frame in [CGRect(x:10,y:0,width:19.5,height:24),CGRect(x:29.5,y:0,width:24.5,height:24)] {
            let tile = try XCTUnwrap(strip.tile(for:frame))
            let image = try XCTUnwrap(tile.cgImage(forProposedRect:nil,context:nil,hints:nil))
            XCTAssertEqual(image.width,Int(frame.width*2))
            XCTAssertEqual(image.height,48)
        }
    }

    @MainActor
    func testRegionUsesOnlyMatchedUnprotectedSlotsInsideTheMenuBar() async throws {
        func entry(_ x: CGFloat, y: CGFloat = 0, locked: Bool = false) -> BarEntry {
            BarEntry(id:UInt32(x),name:"sample",icon:NSImage(),protected:locked,
                     frame:CGRect(x:x,y:y,width:24,height:24),pid:7)
        }
        func mark(_ entry: BarEntry) -> Mark { Mark(id:entry.identity,frame:entry.frame) }
        let a = entry(200), b = entry(342.5), locked = entry(420,locked:true)
        let others = [locked,entry(465),entry(610),entry(615),entry(701,y:1),entry(788)]
        let map = BarMap(control:CGRect(x:470,y:0,width:24,height:24),entries:[a,b]+others)
        func bounds(_ targets: [Mark]) -> CGRect? {
            BarRegion.bounds(of:targets,in:map,screenWidth:800)
        }
        XCTAssertEqual(bounds([mark(a)]),a.frame)
        XCTAssertEqual(bounds([mark(b),mark(a)]),a.frame.union(b.frame))
        XCTAssertNil(bounds([]))
        XCTAssertNil(bounds([mark(a),mark(a)]))
        XCTAssertNil(bounds([mark(entry(100))]))
        XCTAssertNil(bounds([Mark(id:a.identity,frame:b.frame)]))
        for item in others { XCTAssertNil(bounds([mark(a),mark(item)])) }
    }

    @MainActor
    func testShortAndLongRunsTransferAtTheSameBiteBoundary() async throws {
        for x in [100,330,405,680] {
            let item = BarEntry(id:42,name:"sample",icon:HoundArt.statusIcon(),protected:false,
                                frame:CGRect(x:x,y:0,width:24,height:24),pid:7)
            let map = BarMap(control:CGRect(x:370,y:0,width:24,height:24),entries:[item])
            let board = RelayBoard(map,width:800,notch:nil)
            let target = Target(mark:try XCTUnwrap(board.stations.first),icon:item.icon)
            let round = RelayRound(target:target,start:1,board:board)
            let trip = round.trip
            XCTAssertEqual(round.stage(at:trip.arrive-0.01,reduced:false),.approaching)
            XCTAssertEqual(round.stage(at:trip.arrive,reduced:false),.biting)
            XCTAssertEqual(round.frame(at:trip.rip-0.001)?.parcel,0)
            for t in [trip.rip,trip.rip+0.3,trip.turn,(trip.turn+trip.delivered)/2] {
                XCTAssertEqual(round.stage(at:t,reduced:false),.carrying)
                XCTAssertEqual(round.frame(at:t)?.parcel,1)
            }
            XCTAssertEqual(round.stage(at:1.39,reduced:true),.approaching)
            XCTAssertEqual(round.stage(at:1.41,reduced:true),.carrying)
        }
    }
}
