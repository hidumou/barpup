import AppKit

/// A single sample drives both rendering and cancellation. Sampling the
/// running trip avoids jumping back to the icon when Escape is pressed.
struct FetchFrame {
    var center: CGPoint
    var height: CGFloat
    var right: Bool
    var pose: HoundArt.Pose
    var phase: Double
    var jaw = 0.0
    var strain = 0.0
    var shake = 0.0
    var portrait = false
    var parcel = 0.0
    var pivot: Double?
}

struct FetchRecall {
    let origin: FetchFrame
    let home: CGPoint
    let start: Double
    var carrying = false
    var hurried = true
    private var distance: CGFloat { abs(home.x-origin.center.x) }
    private var run: Double { distance < 1 ? 0 : hurried ? 0.16 + distance/355 : 0.34 + distance/230 }
    var end: Double { start+run+0.22 }

    func frame(at t: Double) -> FetchFrame {
        let age = max(t-start,0)
        let p = run == 0 ? 0 : min(1,age/run)
        // No wind-up on recall. Keep the stride moving until the doorstep,
        // then duck through the door, including when called from the porch.
        let settle = FetchTrip.smooth((age-run)/0.22)
        let s = run == 0 ? settle : 1-pow(1-p,1.28)
        let x = origin.center.x+(home.x-origin.center.x)*s
        let y = origin.center.y+(home.y-origin.center.y)*s-1.35*sin(p * .pi)+2*settle
        let right = home.x > origin.center.x
        let turning = age < 0.09 && (origin.portrait || right != origin.right)
        let pivot = turning && carrying ? FetchTrip.smooth(age/0.09) : nil
        return FetchFrame(center:CGPoint(x:x,y:y),height:origin.height*(1-settle),
                          right:right,pose:carrying ? .carry : .run,phase:origin.phase+age*1.4+distance*s/58,
                          portrait:turning || distance < 1 || settle > 0.15,parcel:carrying ? 1 : 0,pivot:pivot)
    }
}

struct FetchTrip {
    let side: CGFloat
    let goal: CGPoint
    let home: CGPoint
    let size: CGFloat
    let height: CGFloat
    let depart: Double
    let arrive: Double
    let rip: Double
    let turn: Double
    let delivered: Double
    var end: Double { delivered+0.28 }
    var contact: CGFloat { goal.x+side*(size/2+height*0.8) }

    // Short hops get a discernible wind-up. Long runs have a slightly
    // longer stride and still take more time in both directions.
    static func travel(_ distance: CGFloat) -> Double {
        let d = abs(distance)
        return 0.60+d/(149+103*d/(d+340))
    }

    static func smooth(_ value: Double) -> Double {
        let p = min(1,max(0,value))
        return p*p*(3-2*p)
    }

    static func pace(_ value: Double) -> Double {
        let p = min(1,max(0,value))
        let ramp = 0.18
        if p < ramp { return p*p/(2*ramp*(1-ramp)) }
        if p > 1-ramp { return 1-pace(1-p) }
        return (p-ramp/2)/(1-ramp)
    }

    func shake(at time: Double) -> Double {
        let q = (time-arrive)/(rip-arrive)
        let envelope = Self.smooth((q-0.11)*5)*Self.smooth((1-q)*6)
        return envelope*sin((q*2.4+q*q)*2*Double.pi)
    }
}

struct RelayRound {
    var target: Target
    let start: Double
    let trip: FetchTrip
    let porch: CGPoint
    let pupHeight: CGFloat
    var end: Double { trip.end }

    init(target: Target, start: Double, board: RelayBoard) {
        self.target = target
        self.start = start
        porch = board.porch
        pupHeight = board.pupHeight
        let height = min(board.lane.height*0.76,22)
        let frame = target.mark.frame
        let goal = frame.center
        let size = min(23,frame.height*0.73,frame.width-2)
        let half = size*0.5 + height*0.8
        let dx = board.home.x-goal.x
        var side: CGFloat = dx >= 0 ? 1 : -1
        if abs(dx) < half+32 { side *= -1 }
        if goal.x-board.lane.minX < half+height*1.35 { side = 1 }
        if board.lane.maxX-goal.x < half+height*1.35 { side = -1 }
        let depart = start+0.26
        let arrive = depart+FetchTrip.travel(dx-side*half)
        let rip = arrive+1.23
        let turn = rip+0.49
        let delivered = turn+FetchTrip.travel(dx-side*(half+size*0.94))*1.12
        trip = FetchTrip(side:side,goal:goal,home:board.home,size:size,height:height,
                         depart:depart,arrive:arrive,rip:rip,turn:turn,delivered:delivered)
    }

    func bite(at t: Double) -> Double {
        min(1,max(0,(t-trip.arrive)/(trip.rip-trip.arrive)))
    }

    // Replace the live slot with the same artwork for the bite. On the
    // break frame ownership moves directly to the mouth, even on short hops
    // where the dog already faces the kennel and never needs to pivot.
    enum Stage { case approaching, biting, carrying }

    func stage(at t: Double, reduced: Bool) -> Stage {
        if reduced { return t < start+0.4 ? .approaching : .carrying }
        if t < trip.arrive { return .approaching }
        return t < trip.rip ? .biting : .carrying
    }

    func tension(at t: Double) -> Double {
        let q = bite(at:t)
        if q < 0.5 { return 0.54*pow(sin(2 * .pi*q),2) }
        return FetchTrip.smooth((q-0.5)*2.5)
    }

    func pull(at t: Double) -> CGFloat { trip.size*0.36*tension(at:t) }

    func frame(at t: Double) -> FetchFrame? {
        guard t >= trip.depart else { return nil }
        let height = trip.height
        let x = trip.contact
        let y = trip.goal.y
        if t < trip.arrive {
            let p = (t-trip.depart)/(trip.arrive-trip.depart)
            let s = FetchTrip.pace(p)
            let scale = pupHeight+(height-pupHeight)*FetchTrip.smooth(p*4)
            let stride = (t-trip.depart)*1.5+abs(porch.x-x)*s/54
            let center = CGPoint(x:porch.x+(x-porch.x)*s,
                                 y:porch.y+(y-porch.y)*s-1.8*sin(p * .pi))
            return FetchFrame(center:center,height:scale,right:p > 0.80 ? trip.side < 0 : x > porch.x,
                              pose:p>0.82 ? .leap : .run,phase:stride,jaw:FetchTrip.smooth((p-0.73)*5))
        }
        let recoil = pull(at:t)+trip.size*0.58*FetchTrip.smooth((t-trip.rip)/0.17)
        let launch = x+trip.side*recoil
        let backRight = trip.home.x > launch
        if t < trip.turn {
            let force = tension(at:t)
            let pop = FetchTrip.smooth((t-trip.rip)/0.26)
            let center = CGPoint(x:launch,y:y-sin(pop * .pi)*1.7)
            let carrying = t >= trip.rip
            let facing = trip.side < 0
            let pivot = FetchTrip.smooth((t-trip.rip-0.21)/0.24)
            if facing != backRight && pivot > 0.05 && pivot < 0.95 {
                return FetchFrame(center:center,height:height,right:backRight,pose:.carry,
                                  phase:pivot,jaw:0.45,portrait:true,parcel:1,pivot:pivot)
            }
            return FetchFrame(center:center,height:height,right:pivot < 0.5 ? facing : backRight,
                              pose:carrying ? .carry : force>0.08 ? .tug : .bite,
                              phase:(t-trip.arrive)*2.3,jaw:1-FetchTrip.smooth((t-trip.arrive)*6),
                              strain:force*(1-pop),shake:trip.shake(at:t),parcel:carrying ? 1 : 0)
        }
        let s = FetchTrip.pace((t-trip.turn)/(trip.delivered-trip.turn))
        let settle = FetchTrip.smooth((t-trip.delivered+0.10)/0.27)
        let stride = (t-trip.turn)*1.35+abs(trip.home.x-launch)*s/56
        let center = CGPoint(x:launch+(trip.home.x-launch)*s,y:y-1.55*sin(s * .pi))
        return FetchFrame(center:center,height:height*(1-settle),right:backRight,
                          pose:.carry,phase:stride,parcel:1)
    }
}
