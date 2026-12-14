import AppKit
import XCTest
@testable import BarPup

final class TornIconTests: XCTestCase {
    private let palette: [UInt32] = [0xFFFF0000,0xFF00FF00,0x80000080,0xFF00FFFF]
    private let center = CGPoint(x:40,y:40)

    private func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return try XCTUnwrap(CGContext(data:nil,width:width,height:height,bitsPerComponent:8,
            bytesPerRow:width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:format))
    }

    // Different quadrants reveal mirroring, tinting and lost partial alpha.
    @MainActor
    private func icon(_ width: Int, _ height: Int) throws -> NSImage {
        let context = try bitmap(width,height)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to:UInt32.self)
        for y in 0..<height {
            for x in 0..<width {
                data[y*width+x] = palette[(y < height/2 ? 0 : 2)+(x < width/2 ? 0 : 1)]
            }
        }
        return NSImage(cgImage:try XCTUnwrap(context.makeImage()),
                       size:CGSize(width:width/2,height:height/2))
    }

    @MainActor
    private func render(_ draw: () -> Void) throws -> [UInt32] {
        let context = try bitmap(80,80)
        context.translateBy(x:0,y:80)
        context.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:true)
        draw()
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to:UInt32.self)
        return Array(UnsafeBufferPointer(start:pixels,count:80*80))
    }

    @MainActor
    func testStampFitsBothAxesAndCentersWithoutBlending() async throws {
        let frame = CGRect(x:22,y:26,width:36,height:28)
        for (w,h,expected) in [(20,10,CGRect(x:22,y:31,width:36,height:18)),
                               (10,20,CGRect(x:33,y:26,width:14,height:28))] {
            let image = try icon(w,h)
            let pixels = try render { stamp(image,in:frame) }
            XCTAssertEqual(Set(pixels),Set(palette+[0]))
            let painted = pixels.indices.filter { pixels[$0] != 0 }
            XCTAssertEqual(painted.count,Int(expected.width*expected.height))
            XCTAssertTrue(painted.allSatisfy { expected.contains(CGPoint(x:$0%80,y:$0/80)) })
        }
    }

    @MainActor
    func testRotatedCarryPreservesTheSourcePalette() async throws {
        let image = try icon(32,16)
        let pixels = try render {
            NSGraphicsContext.current?.cgContext.translateBy(x:center.x,y:center.y)
            NSGraphicsContext.current?.cgContext.rotate(by:0.28)
            stamp(image,in:centered(.zero,15.5))
        }
        XCTAssertEqual(Set(pixels),Set(palette+[0]))
    }

    @MainActor
    func testStretchMaintainsOrientationAndOnlyExtendsTheBitingAxis() async throws {
        for (w,h) in [(32,16),(16,32)] {
            let image = try icon(w,h)
            let still = try render { stamp(image,in:centered(center,32)) }
            XCTAssertEqual(try render {
                TornIcon.draw(image,center:center,size:32,pull:0,force:0,rip:0)
            },still)
            let pulled = try render {
                TornIcon.draw(image,center:center,size:32,pull:4,force:0.8,rip:0)
            }
            XCTAssertEqual(Set(pulled),Set(palette+[0]))
            let painted = pulled.indices.filter { pulled[$0] != 0 }
            let xs = painted.map { $0%80 }
            XCTAssertEqual(xs.min(),40-w/2-4)
            XCTAssertEqual(xs.max(),40+w/2+3)
            XCTAssertTrue(painted.allSatisfy { (40-h/2..<40+h/2).contains($0/80) })
            for (index,p) in [(34,38),(46,38),(34,42),(46,42)].enumerated() {
                XCTAssertEqual(pulled[p.1*80+p.0],palette[index])
            }
        }
    }

    @MainActor
    func testTearOpensClearGapsWithoutRecoloringTheThreads() async throws {
        let image = try icon(32,24)
        let pull = try render {
            TornIcon.draw(image,center:center,size:32,pull:6,force:1,rip:0)
        }
        let torn = try render {
            TornIcon.draw(image,center:center,size:32,pull:6,force:1,rip:1)
        }
        XCTAssertEqual(Set(torn),Set(palette+[0]))
        let seam = (34...45).map { $0*80+40 }.filter { pull[$0] != 0 }
        XCTAssertTrue(seam.contains { torn[$0] == 0 })
        XCTAssertTrue(seam.contains { torn[$0] == pull[$0] })
        XCTAssertTrue(torn.indices.allSatisfy { torn[$0] == 0 || torn[$0] == pull[$0] })
    }
}
