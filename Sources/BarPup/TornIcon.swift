import AppKit

/// Stretch the original pixels around a jagged tear until the dog takes hold.
enum TornIcon {
    private static let teeth: [CGFloat] = [-1, 1, 2, 0, -2, -1, 1, 0, 2, 1, -1, 0, -2, 1, 2, -1]

    private static func buffer(_ width: Int, _ height: Int, space: CGColorSpace) -> CGContext? {
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:4*width,
                         space:space,bitmapInfo:format)
    }

    static func draw(_ icon: NSImage, center: CGPoint, size: CGFloat, pull: CGFloat,
                     force: Double, rip: Double) {
        let fit = aspectFit(icon.size,in:centered(center,size))
        guard size > 0, !fit.isEmpty, let cg = NSGraphicsContext.current?.cgContext else { return }
        let reach = fit.width/2 + max(0,pull)
        let strain = min(1,max(0,CGFloat(force)*0.55 + pull/fit.width*0.65))
        let tear = min(1,max(0,CGFloat(rip)))
        guard strain > 0 || tear > 0 else { stamp(icon,in:fit); return }

        // Sample native pixels, bounding temporary textures on HiDPI screens.
        guard let source = icon.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return }
        let scale = min(1,128/CGFloat(max(source.width,source.height)))
        let sw = max(1,Int((CGFloat(source.width)*scale).rounded()))
        let sh = max(1,Int((CGFloat(source.height)*scale).rounded()))
        let space = source.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let w = Int(ceil(reach*2))*2, h = Int(ceil(fit.height*2))
        guard let texture = buffer(sw,sh,space:space), let part = buffer(w,h,space:space),
              let src = texture.data?.assumingMemoryBound(to:UInt32.self),
              let dst = part.data?.assumingMemoryBound(to:UInt32.self) else { return }
        texture.interpolationQuality = .none
        texture.setBlendMode(.copy)
        texture.draw(source,in:CGRect(x:0,y:0,width:sw,height:sh))
        part.clear(CGRect(x:0,y:0,width:w,height:h))
        let waist = 1-0.54*strain

        // The edges split first. A few narrow threads hold the centre
        // together until the bite ends. Every surviving pixel is copied
        // unchanged, including its original alpha.
        for row in 0..<h {
            let v = (CGFloat(row)+0.5)*2/CGFloat(h)-1
            let band = min(15,max(0,Int((v/waist+1)*8)))
            let k = teeth[band]
            let opened = min(1,max(0,(tear - 0.77*max(0,1-abs(v)/waist))*3))
            let seam = k*fit.width*0.042*tear
            let gap = fit.width*opened*(0.04+0.11*tear+0.08*abs(v))
            let thread = band == 6 || band == 9
            for col in 0..<w {
                let u = (CGFloat(col)+0.5)*2/CGFloat(w)-1
                let x = u*reach-seam
                let edge = gap*(1+(x < 0 ? -1 : 1)*0.11*k)
                if !thread && abs(x) < edge { continue }
                let a = abs(u)
                let height = 1-strain*(0.1+0.44*(1-a)*(1-a))
                let y = v/height
                guard abs(y) < 1 else { continue }
                let tooth = max(0,1-abs(abs(y)-0.30)*6)
                if a > 1-tooth*0.09*strain { continue }
                let mapped = u*(1-0.72*strain*(1-a))
                let sx = min(sw-1,Int((mapped+1)*0.5*CGFloat(sw)))
                let sy = min(sh-1,Int((y+1)*0.5*CGFloat(sh)))
                dst[row*w+col] = src[sy*sw+sx]
            }
        }
        guard let image = part.makeImage() else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.interpolationQuality = .none
        cg.setShouldAntialias(false)
        cg.translateBy(x:center.x,y:center.y)
        cg.scaleBy(x:1,y:-1)
        cg.draw(image,in:CGRect(x:-reach,y:-fit.height/2,width:reach*2,height:fit.height))
    }
}
