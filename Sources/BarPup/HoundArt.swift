import AppKit

/// Side-view sprites. One cell is 1/25 of a dog's height. Motion is evaluated
/// before the outer two ink lines so joints stay connected even mid-stride.
enum HoundArt {
    enum Pose { case run, wait, bite, carry, tug, leap }

    private static let black = 0x171322
    private static let white = 0xFFFEEE
    private static let shade = 0xC9BDAB

    private struct Coat {
        let back, light, shadow, collar, trim: Int
        let rump, tail, knee: Int
    }

    private static let coats = [
        Coat(back: 0xED7930, light: 0xFFBB55, shadow: 0xB33E23, collar: 0x28E3CB, trim: 0x0584AA,
             rump: -11, tail: 3, knee: 5),
        Coat(back: 0x43465C, light: 0x878FAB, shadow: 0x28293E, collar: 0xFF596A, trim: 0xBC2353,
             rump: -10, tail: 4, knee: 4),
        Coat(back: 0xFFF1D3, light: 0xFFFFFF, shadow: 0xD5AC7F, collar: 0xB485FF, trim: 0x6744FD,
             rump: -9, tail: 2, knee: 3),
        // Snowy spitz, patchwork pup and a long-eared cream retriever.
        Coat(back: 0xFFFFFF, light: 0xFFFFFF, shadow: 0xC3D9EF, collar: 0x12D6E8, trim: 0x0073A8,
             rump: -9, tail: 5, knee: 4),
        Coat(back: 0x1DD9CE, light: 0x88FFDC, shadow: 0x3263AD, collar: 0xFF5C90, trim: 0xB31465,
             rump: -11, tail: 3, knee: 5),
        Coat(back: 0xFFE1A1, light: 0xFFF4CF, shadow: 0xCF8E54, collar: 0xFF8296, trim: 0xD63869,
             rump: -12, tail: 3, knee: 4)
    ]

    // A tiny signed-coordinate raster. Layers paint over one another, then the
    // final silhouette gets a dark outline and a light rim for dark desktops.
    private struct Grid {
        private var pixels = [Int](repeating: -1, count: 56 * 36)

        // Bend from the shoulder to the jaw only while painting the head.
        // The jaw and the cut-out between its teeth share the full offset.
        var headTilt = 0

        mutating func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rgb: Int) {
            guard w > 0 && h > 0 else { return }
            for col in x..<(x+w) {
                let pivot = min(16,max(0,col+1))
                let shift = (pivot * headTilt + headTilt.signum()*8)/16
                assert((-28..<28).contains(col) && y+shift >= -18 && y+h+shift <= 18)
                for row in y..<(y+h) {
                    pixels[(row+18+shift)*56+col+28] = rgb
                }
            }
        }

        mutating func stroke(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int, _ size: Int, _ color: Int) {
            let length = max(abs(dx-x),abs(dy-y),1)
            for i in 0...length {
                let t = Double(i) / Double(length)
                let u = x + Int((Double(dx-x)*t).rounded())
                let v = y + Int((Double(dy-y)*t).rounded())
                box(u-size/2,v-size/2,size,size,color)
            }
        }

        mutating func stamp(_ glyph: [String], x: Int, y: Int, colors: [Character:Int]) {
            for (row, line) in glyph.enumerated() {
                for (col, token) in line.enumerated() {
                    if let rgb = colors[token] { box(x+col,y+row,1,1,rgb) }
                }
            }
        }

        mutating func border(_ color: Int) {
            let original = pixels
            for i in 56..<(pixels.count-56) where original[i] == -1 {
                if original[i-1] >= 0 || original[i+1] >= 0 || original[i-56] >= 0 || original[i+56] >= 0 {
                    pixels[i] = color
                }
            }
        }

        func render(_ center: CGPoint, unit: CGFloat, right: Bool = true) {
            guard unit > 0, let cg = NSGraphicsContext.current?.cgContext else { return }
            cg.saveGState()
            defer { cg.restoreGState() }
            cg.translateBy(x:center.x,y:center.y)
            cg.scaleBy(x:right ? unit : -unit,y:unit)
            cg.setShouldAntialias(false)
            for row in 0..<36 {
                var i = row*56
                while i < (row+1)*56 {
                    let color = pixels[i]
                    let start = i
                    repeat { i += 1 } while i < (row+1)*56 && pixels[i] == color
                    if color < 0 { continue }
                    cg.setFillColor(red:CGFloat((color >> 16) & 255)/255,
                                    green:CGFloat((color >> 8) & 255)/255,
                                    blue:CGFloat(color & 255)/255,alpha:1)
                    cg.fill(CGRect(x: start%56-28, y:row-18, width:i-start, height:1))
                }
            }
        }
    }

    private struct Dog {
        let breed: Int
        let pose: Pose
        let cycle: Double
        let coat: Coat
        let rise: Int
        let pull: Int
        let back: Int
        let nose: Int
        let gap: Int
        let brace: Int
        var clamped: Bool { pose == .bite || pose == .carry || pose == .tug || gap > 0 }

        init(_ index: Int, _ pose: Pose, _ phase: Double, jaw: Double, strain: Double) {
            breed = (index % coats.count + coats.count) % coats.count
            self.pose = pose
            coat = coats[breed]
            cycle = phase * 2 * .pi
            gap = Int((min(1,max(0,jaw)) * 5).rounded())
            brace = Int((min(1,max(0,strain)) * 4).rounded())
            pull = -brace
            back = coat.rump + pull
            switch pose {
            case .run, .carry:
                rise = Int((cos(2 * cycle)).rounded())
                nose = pose == .carry ? 0 : rise
            case .leap:
                rise = 0
                nose = -1
            case .wait:
                rise = sin(cycle) > 0.5 ? -1 : 0
                nose = rise - 1
            case .bite, .tug:
                rise = brace / 2 + (brace < 2 && cos(cycle) < -0.3 ? 1 : 0)
                nose = 0
            }
        }

        func tail(_ g: inout Grid) {
            let base = back+1, y = rise
            let wag = Int((sin(cycle + 0.4) * (pose == .wait ? 3 : 2)).rounded())
            let stretch = pose == .run || pose == .carry || pose == .leap
            let bend = base - (stretch ? 6 : 5) + brace/2
            let end = bend - (breed == 1 && !stretch ? -3 : 3)
            // Reserve two cells for the ink lines even on the highest tail swing.
            let ty = max(-8, y + (stretch ? -4 : -7) + wag + brace)
            let size = coat.tail
            let color = breed == 2 ? black : coat.shadow
            g.stroke(base,y,bend,ty+2,size+1,color)
            g.stroke(bend,ty+2,end,ty,size+1,color)
            g.stroke(base,y-1,bend,ty+1,size,coat.back)
            g.stroke(bend,ty+1,end,ty-1,size,coat.light)
            g.box(end-1,ty-2,3,size,white)
            if breed == 1 { g.box(end,ty-2,2,2,white) }
            if breed == 3 {
                // A broad turned-up plume with a scalloped tip.
                g.box(bend-1,ty-4,4,4,coat.back)
                g.box(bend+2,ty-3,3,3,coat.back)
                g.box(bend,ty-2,3,2,coat.shadow)
                g.box(bend-2,ty-2,3,2,coat.back)
            } else if breed == 4 {
                g.stroke(end,ty,bend,ty+1,3,0x874BF5)
                g.box(end-1,ty-1,3,3,0xFF558E)
            }
        }

        // Diagonal paw pairs plant together. The returning paw lifts off the
        // ground, with the back knee flexing in the opposite direction.
        func leg(_ g: inout Grid, front: Bool, near: Bool) {
            let direction = front ? 1 : -1
            let hip = (front ? 4 + pull : back+3) + (near ? -1 : 2)
            let jointY = coat.knee + rise
            let t = cycle + (near == front ? 0 : .pi)
            var pawX = hip, pawY = 9
            switch pose {
            case .run, .carry:
                pawX += Int((cos(t) * 5).rounded())
                pawY -= Int((max(0,sin(t)) * 3).rounded())
            case .leap:
                pawX += direction * (near ? 8 : 4)
                pawY = near ? 5 : 7
            case .wait:
                if front && !near && sin(t) > 0.3 {
                    pawX += 2
                    pawY -= 2
                }
            case .bite:
                pawX += direction * 2
            case .tug:
                pawX += direction * (near ? 4 : 2) - pull
            }
            if brace > 0 && (pose == .tug || pose == .bite) {
                // Haunches sink and shoulders retreat. The planted front
                // paws reach forward rather than sliding back with the hips.
                if front { pawX = (near ? 6 : 9) + brace }
                else { pawX = hip - (near ? 3 : 1) }
            }
            let kneeX = (hip + pawX)/2 + (front ? -1-brace/2 : 1+brace/2)
            let kneeY = (jointY + pawY)/2
            let base = near ? coat.back : coat.shadow
            let paw = near ? white : shade
            g.stroke(hip,jointY-2,kneeX,kneeY,breed == 2 ? 3 : 4,base)
            g.stroke(kneeX,kneeY,pawX,pawY,3,base)
            g.box(pawX-1,pawY-1,3,2,paw)
            g.box(pawX-1,pawY,4,2,paw)
            g.box(pawX-1,pawY+1,4,1,near ? shade : 0x97828B)
            if front && brace > 1 {
                g.box(pawX+2,pawY,2,1,white)
                g.box(pawX+3,pawY+1,2,1,black)
            }
        }

        func torso(_ g: inout Grid) {
            let y = rise + (breed == 0 ? 1 : 0)
            let h = breed == 2 ? 7 : 8
            g.box(back+1,y-4,5-back,h+1,coat.shadow)
            g.box(back,y-3,6-back,h,coat.back)
            g.box(back+1,y-4,6-back,2,coat.light)
            g.box(back+2,y-3,6-back,4,coat.back)
            g.box(back+4,y+h-6,3-back,3,white)
            g.box(1+pull,y-2,7-pull,6,white)
            if breed == 1 {
                g.box(back+2,y-3,1-back,3,coat.shadow)
                g.box(back+3,y,4,1,coat.light)
                g.box(back+1,y+2,3,2,coat.light)
            } else if breed == 2 {
                g.box(back+1,y-3,4,3,black)
                g.box(back+2,y-4,2,5,black)
                g.box(-2+pull,y-1,3,3,black)
                g.box(back+3,y+2,2,2,black)
            } else if breed == 3 {
                g.box(back+2,y-5,6,3,coat.back)
                g.box(back-1,y-2,2,5,coat.back)
                g.box(back+3,y+2,7,3,coat.back)
                g.box(2+pull,y+3,5,3,coat.back)
            } else if breed == 4 {
                // The colours are attached to the fur, even at full stretch.
                g.box(back,y-3,6,6,0x8655F6)
                g.box(back+4,y-4,5,5,0xFF5692)
                g.box(back+8,y-4,4,4,0xFFB444)
                g.box(back+3,y,3,3,0x8655F6)
            } else if breed == 5 {
                g.box(back+1,y-4,6,3,0xF8B267)
                g.box(back+2,y-2,3,3,0xF8B267)
                g.box(back+7,y-2,2,2,0xF8B267)
            }
            if brace > 0 {
                g.stroke(1+pull,y-1,6,-2,5,coat.light)
                g.stroke(2+pull,y+1,6,0,4,white)
                g.stroke(2+pull,y+3,6,2,1,shade)
            }
            let flap = Int((sin(cycle+1.5)*1.5).rounded())
            g.stroke(4+pull,y-2,-1+pull,y-4+flap,2,coat.trim)
            g.box(-3+pull,y-5+flap,3,2,coat.collar)
            g.stroke(2+pull,y-2,6+pull,y+2,3,coat.trim)
            g.stroke(3+pull,y-3,7+pull,y+1,2,coat.collar)
            g.box(5+pull,y+2,3,3,0xDA7527)
            g.box(5+pull,y+2,2,2,0xFFE867)
        }

        func head(_ g: inout Grid) {
            // Raise the cheeks on opening. The bite point itself stays fixed.
            let y = clamped ? -(gap / 3) : nose
            let flick = Int((sin(cycle-0.8)*1.3).rounded())
            let ear = max(-11,y + (breed == 1 ? -11 : -10)) + brace
            if breed != 2 && breed != 5 {
                g.stroke(10,y-6,12+flick-brace,ear+1,3,coat.shadow)
                g.box(11+flick-brace,ear,2,3,coat.light)
            }
            g.box(3,y-6,12,7,coat.back)
            g.box(5,y-8,8,10,coat.light)
            g.box(4,y-7,10,9,coat.back)
            g.box(5,y-6,11,6,coat.back)
            g.box(4,y-2,11,4,white)
            g.box(6,y+1,7,2,shade)
            if breed == 0 {
                g.box(13,y-7,1,5,white)
                g.box(14,y-5,1,4,white)
            } else if breed == 1 {
                g.box(8,y-5,6,4,white)
                g.box(8,y-3,4,3,white)
                g.box(12,y-6,2,2,white)
                g.box(4,y-4,4,3,coat.light)
            } else if breed == 2 {
                g.box(9,y-6,5,5,0x493A36)
                g.box(10,y-7,3,7,0x493A36)
            } else if breed == 3 {
                g.box(5,y-9,4,2,coat.back)
                g.box(1,y-5,5,6,coat.back)
                g.box(2,y-1,7,4,coat.back)
                g.box(7,y+1,6,2,coat.back)
                g.box(2,y-2,1,3,coat.shadow)
                g.box(3,y+1,2,2,coat.shadow)
                g.box(6,y+3,3,1,coat.shadow)
            } else if breed == 4 {
                g.box(8,y-7,7,5,0xFFB444)
                g.box(6,y-7,3,4,0xFF5692)
                g.box(14,y-5,2,4,0xFFB444)
            } else if breed == 5 {
                g.box(12,y-6,3,5,coat.light)
            }

            // The near ear flaps in the slipstream or folds down while pulling.
            if breed == 5 {
                let sweep = (pose == .run || pose == .carry || pose == .leap ? -3 : 0) - brace
                let tip = 2+sweep-g.headTilt/2
                g.stroke(5,y-5,tip,y+flick,6,0x985631)
                g.stroke(5,y-6,tip,y-1+flick,5,0xDF914B)
                g.box(4,y-7,3,2,0xFFC173)
                g.box(tip-1,y+flick,3,2,0xB4673B)
            } else if breed == 2 {
                let swing = (pose == .run || pose == .carry || pose == .leap ? -2 : 0) - brace
                g.stroke(5,y-5,2+swing,y-2+flick-brace,5,black)
                g.box(1+swing,y-1+flick-brace,4,3,black)
                g.box(2+swing,y-1+flick-brace,2,1,0x686074)
            } else {
                let tip = (clamped ? 1 : 3) + flick - brace - g.headTilt/3
                let peak = ear + (clamped ? 2 : 0)
                g.stroke(5,y-5,tip,peak+1,3,coat.shadow)
                g.stroke(7,y-5,tip+1,peak+1,3,breed == 4 ? 0x8655F6 : coat.back)
                g.stroke(5,y-5,tip+1,peak+2,2,0xFF9A87)
                g.box(tip,peak,2,1,coat.light)
            }

            // Big glinting eye, eyebrows, cheek and the outlined black nose.
            if brace >= 3 {
                g.stroke(9,y-6,13,y-3,2,black)
                g.stroke(10,y-1,13,y-3,2,black)
            } else if pose == .wait && cos(cycle) < -0.95 {
                g.box(10,y-3,4,1,black)
            } else {
                g.box(10,y-5,4,4,black)
                g.box(11,y-5,2,2,white)
                if breed == 1 { g.box(11,y-2,2,1,0x58C6FF) }
            }
            if clamped {
                g.stroke(9,y-7,13,y-5,1,black)
            } else {
                g.box(9,y-6,3,1,breed == 2 ? 0xFFD985 : coat.light)
            }
            g.box(7,y-2,2,1,0xFF8C82)
            if clamped {
                muzzle(&g)
            } else {
                g.box(13,y-2,6,4,white)
                g.box(16,y-3,4,3,black)
                g.box(17,y-3,2,1,0x7C7986)
                g.box(11,y,5,2,black)
                g.box(13,y,6,1,black)
                g.box(13,y+1,3,2,0xFF5980)
                g.box(13,y+3,2,1,0xD42A5E)
                g.box(14,y+1,1,1,0xFFB0AB)
            }
        }

        /// Both jaws pivot around the cheek. At full extension the teeth span
        /// ten cells. At rest the mouth meets the target at x = 20, y = 0.
        func muzzle(_ g: inout Grid) {
            for x in 11..<20 {
                let opening = (gap * min(6,x-11) + 3)/6
                g.box(x,-opening,1,opening*2+1,black)
                if x < 17 {
                    g.box(x,opening+1,1,2,shade)
                    if opening >= 2 { g.box(x,opening-2,1,2,0xFF5678) }
                }
                if x >= 13 {
                    g.box(x,-opening-2,1,2,white)
                    g.box(x,opening+1,1,2,white)
                    g.box(x,opening+2,1,1,shade)
                }
            }
            if gap > 0 {
                let fang = min(gap,3)
                g.box(16,-gap,3,1,white)
                g.box(17,-gap,2,fang,white)
                g.box(17,1-gap,1,fang,white)
                g.box(16,gap-fang+1,2,fang,white)
                g.box(15,gap,4,1,white)
                if gap > 2 { g.box(14,1-gap,1,2,white) }
            } else {
                g.box(14,0,2,1,white)
                g.box(17,0,1,1,white)
            }
            g.box(16,-gap-4,4,3,black)
            g.box(17,-gap-4,2,1,0x8F8894)
        }
    }

    private static func tilt(_ shake: Double) -> Int {
        Int((min(1,max(-1,shake))*4).rounded())
    }

    static func muzzleOffset(height: CGFloat, shake: Double) -> CGFloat {
        CGFloat(tilt(shake)) * height / 25
    }

    static func dog(_ index: Int, center: CGPoint, height: CGFloat, right: Bool,
                    pose: Pose, phase: Double, jaw: Double = 0, strain: Double = 0, shake: Double = 0) {
        let actor = Dog(index,pose,phase,jaw:jaw,strain:strain)
        var g = Grid()
        actor.tail(&g)
        actor.leg(&g,front:false,near:false)
        actor.leg(&g,front:true,near:false)
        actor.torso(&g)
        actor.leg(&g,front:false,near:true)
        actor.leg(&g,front:true,near:true)
        g.headTilt = tilt(shake)
        actor.head(&g)
        g.border(black)
        g.border(white)
        // Open the silhouette as well as the painted mouth. The icon behind
        // the dog can then appear between its teeth when the jaws part.
        if actor.gap > 1 {
            let half = actor.gap - 1
            g.box(19,-half,4,2*half+1,-1)
            if half > 2 { g.box(17,-half+2,2,2*half-3,-1) }
        }
        g.render(center,unit:height/25,right:right)
    }

    private static func house(center: CGPoint, height: CGFloat) {
        var g = Grid()
        // Open doorway and raised sill, with alternating boards and nail heads.
        g.box(-10,-4,20,15,0xA23E29)
        for i in 0..<5 {
            let x = -10 + 4*i
            g.box(x,-4,3,13,0xEC8742)
            g.box(x,-3,1,12,0xFFC671)
            g.box(x+1,7,1,1,0x864027)
        }
        g.box(-11,9,22,2,0x6A2C29)
        g.box(-10,9,20,1,0xFFBF64)
        g.box(-6,2,12,9,0xFFCF82)
        g.box(-5,0,10,3,0xFFCF82)
        g.box(-3,-1,6,2,0xFFCF82)
        g.box(-5,3,10,8,black)
        g.box(-4,1,8,2,black)
        g.box(-2,0,4,1,black)
        g.box(-4,8,8,2,0x3E263B)
        g.box(-5,10,10,1,0xFF6367)
        for row in 0...9 {
            let w = min(12,2+row*5/4)
            g.box(-w,row-11,w*2,3,0x922734)
            g.box(-w,row-11,w*2,2,0xE53841)
            g.box(-w,row-11,2,1,0xFF8962)
            g.box(w-2,row-11,2,1,0xFA5A43)
        }
        g.box(-2,-11,4,1,0xFF9C65)
        g.box(-12,-1,24,1,0x73172E)
        g.border(black)
        g.border(white)
        g.render(center,unit:height/26)
    }

    // The portrait peeks through the door and faces us during a turn.
    static func pup(_ index: Int, center: CGPoint, height: CGFloat, phase: Double, jaw: Double) {
        let breed = (index % coats.count + coats.count) % coats.count
        let coat = coats[breed]
        let gap = Int((min(1,max(0,jaw))*3).rounded())
        let beat = sin(phase*2 * .pi)
        let twitch = gap > 1 || beat > 0.54 ? 1 : 0
        var g = Grid()
        if breed == 2 || breed == 5 {
            let outer = breed == 2 ? black : 0x985631
            let inner = breed == 2 ? 0x493A36 : 0xDF914B
            for x in [-8,4] {
                g.box(x,-5,4,8-twitch,outer)
                g.box(x+1,-6,3,7-twitch,inner)
                g.box(x,-4,3,5-twitch,inner)
            }
        } else {
            for x in [-7,3] {
                let top = -7 - (x > 0 ? twitch : (gap > 1 || beat < -0.54 ? 1 : 0))
                let fur = breed == 4 ? 0x8655F6 : coat.shadow
                g.box(x+(x > 0 ? 2 : 0),top,2,2,fur)
                g.box(x,top+1,4,4,fur)
                g.box(x+1,top+2,2,3,breed == 4 ? 0xFF5692 : 0xFF9C8B)
            }
        }
        g.box(-5,-5,10,10,coat.back)
        g.box(-6,-4,12,8,coat.back)
        g.box(-3,-6,6,2,coat.light)
        g.box(-7,-3,14,7,coat.back)
        g.box(-5,3,10,3,white)
        if breed == 1 {
            g.box(-4,-4,6,4,white)
            g.box(-6,-3,10,3,white)
        } else if breed == 2 {
            g.box(0,-5,5,5,0x493A36)
            g.box(1,-4,4,4,0x976855)
        } else if breed == 3 {
            g.box(-2,-7,2,2,coat.back)
            g.box(1,-7,2,2,coat.back)
            g.box(4,3,2,2,coat.shadow)
        } else if breed == 4 {
            g.box(-5,-4,5,5,0xFFB444)
            g.box(1,-5,4,4,0xFF5692)
            g.box(4,-3,2,4,0x8655F6)
        }
        g.box(-6,0,11,4,white)
        g.box(-3,-1,4,2,white)
        for eye in [-6,1] {
            if beat < -0.96 && gap == 0 {
                g.box(eye,-2,3,1,black)
            } else {
                g.box(eye,-3,3,3,black)
                g.box(eye+1,-3,1,1,white)
            }
        }
        g.box(4,1,2,1,0xFF8C82)
        let lift = gap > 1 ? 1 : 0
        g.box(-3,1-lift,4,1,black)
        g.box(-2,2-lift,2,1,black)
        g.box(-4,3-lift,6,1+gap+lift,black)
        if gap > 0 {
            g.box(-3,4,4,2+gap/2,black)
            g.box(-4,3-lift,1,1,white)
            g.box(1,3-lift,1,1,white)
            g.box(-2,4+gap/2,2,2,0xFF5980)
            g.box(-2,6+gap/2,2,1,0xD42A5E)
        } else {
            g.box(-4,2,1,1,black)
            g.box(1,2,1,1,black)
            g.box(-2,4,2,2,0xFF5980)
        }
        g.border(black)
        g.border(white)
        g.render(center,unit:height/20)
    }

    static func openHouseIcon() -> NSImage {
        NSImage(size:NSSize(width:18,height:18),flipped:true) { rect in
            house(center:rect.center,height:17)
            return true
        }
    }

    static func loadedHouseIcon(_ icon: NSImage) -> NSImage {
        NSImage(size:NSSize(width:18,height:18),flipped:true) { rect in
            house(center:rect.center,height:17)
            stamp(icon,in:CGRect(x:6,y:6,width:12,height:12))
            return true
        }
    }

    static func statusIcon() -> NSImage {
        let icon = NSImage(size:NSSize(width:18,height:18),flipped:true) { _ in
            var g = Grid()
            g.stamp([
                "........##........",
                ".......####.......",
                "......######......",
                "....##########....",
                "...##..####..##...",
                "..###........###..",
                ".####..####..####.",
                "##################",
                "##################",
                "..#####....#####..",
                "..####......####..",
                "..###........###..",
                "..###........###..",
                "..###........###..",
                "..###........###..",
                ".####........####."
            ],x:-9,y:-8,colors:["#":0])
            g.render(CGPoint(x:9,y:9),unit:1)
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = "BarPup 狗窝"
        return icon
    }
}
