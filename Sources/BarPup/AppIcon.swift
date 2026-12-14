import AppKit

/// Draw each representation at its native pixel resolution to keep pixel edges crisp.
@MainActor
func exportIconset(to directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for pointSize in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let filename = "icon_\(pointSize)x\(pointSize)\(scale == 2 ? "@2x" : "").png"
            let data = try appIconPNG(pixels: pointSize * scale)
            try data.write(to: directory.appendingPathComponent(filename), options: .atomic)
        }
    }
}

@MainActor
private func appIconPNG(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw CocoaError(.fileWriteUnknown)
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    let cg = graphics.cgContext
    let unit = CGFloat(pixels) / 1024
    cg.translateBy(x: 0, y: CGFloat(pixels))
    cg.scaleBy(x: unit, y: -unit)
    cg.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))

    func color(_ rgb: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: a)
    }

    let sky = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                     cornerWidth: 188, cornerHeight: 188, transform: nil)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -14 * unit), blur: 24 * unit,
                 color: color(0x0A0925, 0.43))
    cg.addPath(sky)
    cg.setFillColor(color(0x130E40))
    cg.fillPath()
    cg.restoreGState()
    cg.addPath(sky)
    cg.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let glow = CGGradient(colorsSpace: space, colors: [
        color(0xFF97C7), color(0x8C5FE6), color(0x3F309B), color(0x211951)
    ] as CFArray, locations: [0, 0.38, 0.71, 1])!
    let origin = CGPoint(x: 470, y: 734)
    cg.drawRadialGradient(glow, startCenter: origin, startRadius: 0,
                          endCenter: origin, endRadius: 650, options: .drawsAfterEndLocation)
    cg.addPath(sky)
    cg.setLineWidth(16)
    cg.setStrokeColor(color(0xC4B2FF, 0.32))
    cg.strokePath()

    cg.setShouldAntialias(false)
    cg.scaleBy(x: 16, y: 16)
    func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: Int) {
        cg.setFillColor(color(rgb))
        cg.fill(CGRect(x: x, y: y, width: w, height: h))
    }
    let outline = 0x170F30
    let palette: [Character: Int] = [
        "#": outline, "w": 0xFFFCED, "c": 0xFFD5AB, "h": 0xFFBE65, "o": 0xF68B35,
        "r": 0xD25327, "b": 0x823028, "s": 0x483044, "p": 0xFF82A0, "l": 0xE83C68,
        "R": 0xFF4240, "Y": 0xFFD170, "M": 0x57F3D2
    ]
    // The centre line runs between columns 31 and 32.
    func mirror(_ rows: [String], y: Int, step: Int = 1) {
        for (i, row) in rows.enumerated() {
            for (j, pixel) in row.reversed().enumerated() {
                guard let rgb = palette[pixel] else { continue }
                let top = y + i * step
                box(32 - (j + 1) * step, top, step, step, rgb)
                box(32 + j * step, top, step, step, rgb)
            }
        }
    }

    if pixels == 16 {
        // Keep the roof, distinct floppy ears and white muzzle at list size.
        mirror([
            ".....R", "...RRR", "..RRYY", ".RRY##", "RRY#oo", ".Ybroo",
            ".Ybo#o", ".Yboow", ".Y#ww#", ".Y#wwp", ".YYwYY"
        ], y: 8, step: 4)
    } else if pixels == 32 {
        mirror([
            "...........RR", "..........RRR", "........RRRYY", ".......RRRYYw",
            ".....RRRRYYww", "....RRRYYY###", "..RRRRYY#####", ".RRRYY##ooooo",
            "RRRYY#broooww", "R#YY#rbooooow", "..YY#boohooow", "..YY#bo##ooow",
            "..YY#bo##ooww", "..YY##roowwww", "..YY##oowww##", "..YY###cwww##",
            "..YY####cc#lp", "..YY####MM#lp", "..YY#wwwwMM##", "..YY#ccccMMYY",
            "..YYYYYYYYYYY"
        ], y: 10, step: 2)
        box(22, 32, 2, 2, 0xFFFFFF)
        box(40, 32, 2, 2, 0xFFFFFF)
    } else {
        // Slatted timber walls, deep archway and a stepped two-tone roof.
        box(13, 25, 38, 27, outline)
        box(14, 26, 36, 24, 0xFFC35D)
        for y in stride(from: 30, to: 49, by: 5) {
            box(14, y, 36, 1, 0xE27A3D)
            box(14, y + 1, 36, 1, 0xFFEA90)
        }
        for side in [-1, 1] {
            for i in 0..<12 {
                let x = side == -1 ? 30 - i * 2 : 32 + i * 2
                let y = 10 + i * 3 / 2
                if i < 9 { box(x, y + 6, 2, 8, 0xFFCE69) }
                box(x, y, 2, 8, outline)
                box(x, y + 1, 2, 6, 0xAE1B45)
                box(x, y + 1, 2, 4, side == -1 ? 0xFF5153 : 0xF12F45)
                box(x, y + 1, 2, 1, 0xFFA07B)
            }
        }
        for (i, width) in [16, 24, 28, 32, 32, 32, 34].enumerated() {
            box(32 - width / 2, 24 + i, width, 26 - i, outline)
        }
        box(25, 45, 14, 3, 0x59E3D4)
        box(12, 48, 40, 5, outline)
        box(13, 49, 38, 2, 0xFF8952)
        box(13, 49, 38, 1, 0xFFDE74)

        mirror([".ww...", "www...", ".wwwww", "www...", ".cc..."], y: 19)
        mirror([
            "...........#####",
            "...#####hhhhhwww",
            "..#roorhhoooowww",
            ".#roorhoooooooww",
            ".#robhooooooooww",
            "#roobrooooooooww",
            "#rob#oooohhoooow",
            "#rob#ooowwwoooww",
            "#rob#oo####oooww",
            "#rob#oo#ww#oowww",
            "#rob#oo#ww#oowww",
            "#rob#oos##sowwww",
            "#bob#oo####wwwww",
            ".#ob#rppowwww###",
            ".#bb#oowwwww####",
            "..##rcwwwwwww###",
            ".....#cwwwwwww##",
            "......#cww###lpp",
            ".......#ccc##lpp",
            "........#####lll",
            ".........#MMM###"
        ], y: 26)
        mirror([
            "....#####.......",
            "...#wwwww#......",
            "..#wwwwwww#.....",
            "..#wcwcwcw#.....",
            "..#ccccccc#.....",
            "...#######......"
        ], y: 46)
        box(30, 40, 2, 1, 0x634665)
        box(31, 47, 2, 2, 0xFFDC78)
    }

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return data
}
