import AppKit
import ScreenCaptureKit

struct StatusArtwork {
    let window: NSImage // Keep original margins for in-place animation.
    let glyph: NSImage  // Only remove transparent margins for the dog.
}

/// A background with the listed status windows and our panels excluded.
struct BarStrip {
    let screenFrame: CGRect
    let region: CGRect
    let image: NSImage

    // Status frames and CGImage crops both start at the top left. Round
    // shared edges once in pixels so adjacent slots never share a column.
    func tile(for frame: CGRect) -> NSImage? {
        guard frame.size.width > 0, frame.size.height > 0, !region.isEmpty,
              region.contains(frame), let source = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
              let space = source.colorSpace else { return nil }
        let sx = CGFloat(source.width)/region.width
        let sy = CGFloat(source.height)/region.height
        let left = ((frame.minX-region.minX)*sx).rounded()
        let top = ((frame.minY-region.minY)*sy).rounded()
        let pixels = CGRect(x:left,y:top,width:((frame.maxX-region.minX)*sx).rounded()-left,
                            height:((frame.maxY-region.minY)*sy).rounded()-top)
        // CGImage.cropping can retain the entire parent. Redraw the crop in
        // the original color space and format into an independent allocation.
        guard !pixels.isEmpty, let crop = source.cropping(to:pixels),
              let copy = CGContext(data:nil,width:crop.width,height:crop.height,
                                   bitsPerComponent:source.bitsPerComponent,bytesPerRow:0,
                                   space:space,bitmapInfo:source.bitmapInfo.rawValue) else { return nil }
        copy.interpolationQuality = .none
        copy.setBlendMode(.copy)
        copy.draw(crop,in:CGRect(origin:.zero,size:pixels.size))
        guard let result = copy.makeImage() else { return nil }
        return NSImage(cgImage:result,size:frame.size)
    }

    func draw(only slots: [CGRect]? = nil) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        if let slots {
            guard !slots.isEmpty else { return }
            cg.clip(to:slots)
        }
        image.draw(in:region,from:.zero,operation:.copy,fraction:1,respectFlipped:true,
                   hints:[.interpolation:NSImageInterpolation.none.rawValue])
    }
}

struct TransferImages {
    let active: BarStrip
    var others: [BarStrip]
    let icons: [BarEntry.Identity:StatusArtwork]
}

struct BarRegion {
    let display: CGDirectDisplayID
    let screenFrame: CGRect
    let region: CGRect
    let targets: [Mark]
    let extractIcons: Bool

    static func bounds(of targets: [Mark], in map: BarMap, screenWidth: CGFloat) -> CGRect? {
        let lane = CGRect(x:0,y:0,width:screenWidth,height:map.control.maxY)
        var area = CGRect.null
        var seen = Set<BarEntry.Identity>()
        for mark in targets {
            let f = mark.frame
            guard seen.insert(mark.id).inserted, map.entry(for:mark) != nil,
                  f.size.width > 0, f.size.height > 0, lane.contains(f),
                  !map.control.intersects(f),
                  !map.entries.contains(where: { $0.identity != mark.id && $0.frame.intersects(f) })
            else { return nil }
            area = area.union(f)
        }
        return area.isEmpty ? nil : area
    }

    @MainActor
    init?(screen: NSScreen, map: BarMap, targets: [Mark], extractIcons: Bool) {
        guard let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              map.control.maxY <= NSStatusBar.system.thickness+screen.safeAreaInsets.top+2,
              let area = Self.bounds(of:targets,in:map,screenWidth:screen.frame.width)
        else { return nil }
        self.targets = targets
        self.extractIcons = extractIcons
        self.display = display
        screenFrame = screen.frame
        region = area
    }
}

@MainActor
enum MenuBarCapture {
    /// One pass per activation. Share the window list and the empty background
    /// across all clicks. A missing individual glyph affects only its own slot.
    static func read(_ regions: [BarRegion], overlay: CGWindowID?) async -> TransferImages? {
        guard !regions.isEmpty, !Task.isCancelled,
              let content = try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        else { return nil }
        var icons: [BarEntry.Identity:StatusArtwork] = [:]
        var strips = [BarStrip]()
        for region in regions {
            guard !Task.isCancelled, let display = content.displays.first(where:{ $0.displayID == region.display })
            else { return nil }
            // Keep the real menu bar and unselected status items. Our own
            // slot covers, menus and notifications must never become wallpaper.
            let status = Int(CGWindowLevelForKey(.statusWindow))
            var excluded = content.windows.filter {
                $0.windowLayer > status ||
                    ($0.windowID == overlay && $0.owningApplication?.processID == getpid())
            }
            let bounds = CGDisplayBounds(region.display)
            let matches: [(Mark,SCWindow)] = region.targets.compactMap { mark in
                let expected = mark.frame.offsetBy(dx:bounds.minX,dy:bounds.minY)
                guard let item = content.windows.first(where: {
                    $0.windowID == mark.id.window && $0.owningApplication?.processID == mark.id.pid &&
                    $0.windowLayer == status && $0.frame == expected
                }) else { return nil }
                return (mark,item)
            }
            if region.extractIcons {
                // A display filter containing only status items can return
                // a fully transparent image. Isolate each window instead.
                for start in stride(from:0,to:matches.count,by:3) {
                    guard !Task.isCancelled else { return nil }
                    let tasks = matches[start..<min(start+3,matches.count)].map { mark,item in
                        Task { @MainActor () -> StatusArtwork? in
                            let filter = SCContentFilter(desktopIndependentWindow:item)
                            guard let image = await capture(filter,rect:nil),
                                  let ink = glyph(image,points:mark.frame.size) else { return nil }
                            return StatusArtwork(window:NSImage(cgImage:image,size:mark.frame.size),glyph:ink)
                        }
                    }
                    for (offset,task) in tasks.enumerated() {
                        if let art = await task.value {
                            let (mark,item) = matches[start+offset]
                            icons[mark.id] = art
                            excluded.append(item)
                        }
                    }
                }
                guard !icons.isEmpty else { return nil }
            } else {
                guard matches.count == region.targets.count else { return nil }
                excluded += matches.map { $0.1 }
            }
            guard !Task.isCancelled else { return nil }
            let filter = SCContentFilter(display:display,excludingWindows:excluded)
            if #available(macOS 14.2, *) { filter.includeMenuBar = true }
            guard let image = await capture(filter,rect:region.region) else { return nil }
            strips.append(BarStrip(screenFrame:region.screenFrame,region:region.region,
                                   image:NSImage(cgImage:image,size:region.region.size)))
        }
        guard let first = strips.first else { return nil }
        return TransferImages(active:first,others:Array(strips.dropFirst()),icons:icons)
    }

    private static func capture(_ filter: SCContentFilter, rect: CGRect?) async -> CGImage? {
        let config = SCStreamConfiguration()
        let size = rect?.size ?? filter.contentRect.size
        let scale = CGFloat(filter.pointPixelScale)
        guard !Task.isCancelled, size.width > 0, size.height > 0, scale > 0 else { return nil }
        config.width = Int((size.width*scale).rounded())
        config.height = Int((size.height*scale).rounded())
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = rect != nil
        if let rect { config.sourceRect = rect }
        return try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
    }

    // Use alpha only to locate the ink. Crop the original CGImage directly,
    // preserving its profile, badge colors and even partially transparent pixels.
    static func glyph(_ image: CGImage, points: CGSize) -> NSImage? {
        let w = image.width, h = image.height
        guard let mask = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                   space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = mask.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        mask.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        var left = w, right = -1, top = h, bottom = -1, transparent = false
        for y in 0..<h {
            for x in 0..<w {
                if pixels[(y*w+x)*4+3] == 0 { transparent = true; continue }
                left = min(left,x)
                right = max(right,x)
                top = min(top,y)
                bottom = max(bottom,y)
            }
        }
        guard transparent, right >= left,
              let ink = image.cropping(to:CGRect(x:left,y:top,width:right-left+1,height:bottom-top+1))
        else { return nil }
        let size = CGSize(width:points.width*CGFloat(ink.width)/CGFloat(w),
                          height:points.height*CGFloat(ink.height)/CGFloat(h))
        return NSImage(cgImage:ink,size:size)
    }
}
