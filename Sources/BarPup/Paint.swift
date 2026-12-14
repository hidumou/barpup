import AppKit

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                  green: CGFloat((rgb >> 8) & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
}

let sun = NSColor(rgb:0xFFDC78)

func centered(_ p: CGPoint, _ size: CGFloat) -> CGRect {
    CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
}

func aspectFit(_ imageSize: CGSize, in rect: CGRect) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0, !rect.isEmpty else { return .zero }
    let scale = min(rect.width/imageSize.width,rect.height/imageSize.height)
    let width = imageSize.width*scale, height = imageSize.height*scale
    return CGRect(x:rect.midX-width/2,y:rect.midY-height/2,width:width,height:height)
}

func stamp(_ image: NSImage, in rect: CGRect) {
    let target = aspectFit(image.size,in:rect)
    guard !target.isEmpty, let cg = NSGraphicsContext.current?.cgContext else { return }
    cg.saveGState()
    defer { cg.restoreGState() }
    cg.interpolationQuality = .none
    cg.setShouldAntialias(false)
    image.draw(in:target,from:.zero,operation:.sourceOver,fraction:1,
               respectFlipped:true,hints:[.interpolation:NSImageInterpolation.none.rawValue])
}
