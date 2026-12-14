import AppKit

enum RelayArt {
    // The capture includes the status item's transparent margins. Rotate the
    // whole window about its own centre, leaving the actual hit target fixed.
    static func wiggle(_ icon: NSImage, in frame: CGRect, index: Int, elapsed: Double,
                       hovered: Bool, reduced: Bool) {
        guard !frame.isEmpty, let cg = NSGraphicsContext.current?.cgContext else { return }
        guard !reduced else { stamp(icon,in:frame); return }

        // Adjacent items rock out of phase. Cap the tip displacement on
        // wide badges and increase amplitude on hover without changing phase.
        let phase = max(0,elapsed)*2 * .pi*3.6 + Double(index)*2.4
        let strength = hovered ? 1.35 : 1.0
        let swing = sin(phase)*strength
        let tilt = min(0.056,1.44/max(frame.width,frame.height))
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x:frame.midX+0.32*swing,y:frame.midY+0.16*sin(2*phase)*strength)
        cg.rotate(by:tilt*swing)
        stamp(icon,in:CGRect(x:-frame.width/2,y:-frame.height/2,width:frame.width,height:frame.height))
    }

    static func draw(_ game: Relay, at t: Double, reduced: Bool) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.clip(to:game.board.lane)
        if let recall = game.recall {
            dog(game.breed,frame:recall.frame(at:t))
            return
        }
        if let round = game.round, !reduced {
            if round.stage(at:t,reduced:false) == .biting { bite(round,at:t) }
            if let frame = round.frame(at:t) {
                dog(game.breed,frame:frame,carrying:round.target.icon)
                return
            }
        }
        let pup = game.waitingFrame(at:t,reduced:reduced)
        dog(game.breed,frame:pup)
        if pup.jaw > 0.4 {
            let side: CGFloat = (game.hover?.frame.midX ?? 0) > pup.center.x ? 1 : -1
            for i: CGFloat in [-1,1] {
                let dash = NSBezierPath()
                let x = pup.center.x+side*pup.height*0.58
                dash.move(to:CGPoint(x:x,y:pup.center.y+i*1.6))
                dash.line(to:CGPoint(x:x+side*3.4*pup.jaw,y:pup.center.y+i*4))
                dash.lineWidth = 1.5
                dash.lineCapStyle = .round
                sun.setStroke()
                dash.stroke()
            }
        }
    }

    private static func bite(_ round: RelayRound, at t: Double) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let trip = round.trip
        let q = round.bite(at:t)
        let shake = trip.shake(at:t)
        let size = trip.size
        let pull = round.pull(at:t)
        let crack = 0.22*FetchTrip.smooth(q*3)+0.78*FetchTrip.smooth((q-0.48)*2.5)
        cg.saveGState()
        // For a single bite the material pivots around the actual teeth,
        // while the planted paws and haunches stay on the ground.
        let pivot = trip.side*(size/2+pull)
        cg.translateBy(x:trip.goal.x+pivot,y:trip.goal.y+HoundArt.muzzleOffset(height:trip.height,shake:shake))
        cg.rotate(by:shake*trip.side*0.31)
        cg.translateBy(x:-pivot,y:0)
        TornIcon.draw(round.target.icon,center:.zero,size:size,pull:pull,
                      force:round.tension(at:t),rip:crack)
        cg.restoreGState()
    }

    static func dog(_ breed: Int, frame f: FetchFrame, carrying icon: NSImage? = nil) {
        guard f.height > 0.3 else { return }
        if f.portrait {
            HoundArt.pup(breed,center:f.center,height:f.height,phase:f.phase,jaw:f.jaw)
        } else {
            HoundArt.dog(breed,center:f.center,height:f.height,right:f.right,pose:f.pose,
                         phase:f.phase,jaw:f.jaw,strain:f.strain,shake:f.shake)
        }
        guard let icon, f.parcel > 0, let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        let sign: CGFloat = f.right ? 1 : -1
        // Keep the glyph upright enough to read. Fit wide status badges to
        // the lane without squashing them into a square or clipping an edge.
        let box = CGSize(width:f.height*1.5,height:f.height*0.86)
        let fit = aspectFit(icon.size,in:CGRect(origin:.zero,size:box))
        guard !fit.isEmpty else { return }
        let size = max(fit.width,fit.height)*f.parcel
        let grip = fit.width*0.34*f.parcel
        if let pivot = f.pivot {
            let reach = -sign*cos(pivot * .pi)*(f.height*0.77+grip)
            cg.translateBy(x:f.center.x+reach,y:f.center.y+f.height*0.12*sin(pivot * .pi))
        } else {
            cg.translateBy(x:f.center.x+sign*f.height*0.77,y:f.center.y)
        }
        if f.pivot == nil { cg.translateBy(x:sign*grip,y:0) }
        let tilt = sign*(0.12+0.07*sin(f.phase*2 * .pi))
        cg.rotate(by:tilt*min(1,f.height/fit.width))
        stamp(icon,in:centered(.zero,size))
    }
}
