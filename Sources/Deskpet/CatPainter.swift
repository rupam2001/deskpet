import AppKit

enum EyeState { case open, closed, happy, narrow, wide }

/// The pet's body language as numbers, so one pose can blend smoothly into the next.
/// Species painters read whichever fields make sense for them.
struct PetPose {
    var gait: CGFloat = 0       // 0 still · 1 walking · 2 running
    var phase: CGFloat = 0      // walk cycle, 0…1
    var sit: CGFloat = 0        // 0 standing · 1 sitting
    var loaf: CGFloat = 0       // 0 · 1 curled up asleep
    var crouch: CGFloat = 0     // squat before a jump, squash on landing
    var air: CGFloat = 0        // legs stretched out mid-jump
    var arch: CGFloat = 0       // angry: arched back, puffed tail
    var dangle: CGFloat = 0     // held by the scruff
    var stretch: CGFloat = 0    // front down, rear up
    var groom: CGFloat = 0      // paw to mouth
    var swat: CGFloat = 0       // paw raised forward
    var eat: CGFloat = 0        // head down to the floor
    var tailUp: CGFloat = 0.55  // 0 down · 1 straight up
    var tailWave: CGFloat = 0.25
    var lookY: CGFloat = 0      // -1 down · 1 up
    var earsBack: CGFloat = 0
    var mouth: CGFloat = 0
    var tilt: CGFloat = 0       // body rotation in the air
    var climb: CGFloat = 0      // clinging to a wall (drawn with tilt = π/2, the wall is the body's "ground")
    var blink: CGFloat = 0
    var eyes: EyeState = .open
    var tongue = false
    var time: CGFloat = 0

    /// Eases the numeric fields toward `t`; the discrete ones switch straight away.
    mutating func ease(toward t: PetPose, rate: CGFloat) {
        let k = min(1, rate)
        func e(_ a: inout CGFloat, _ b: CGFloat, _ m: CGFloat = 1) { a += (b - a) * min(1, k * m) }
        e(&gait, t.gait); e(&sit, t.sit); e(&loaf, t.loaf, 0.7); e(&crouch, t.crouch, 1.6); e(&air, t.air, 1.4)
        e(&arch, t.arch); e(&dangle, t.dangle, 1.5); e(&stretch, t.stretch, 0.7); e(&groom, t.groom)
        e(&swat, t.swat, 1.6); e(&eat, t.eat); e(&tailUp, t.tailUp, 0.6); e(&tailWave, t.tailWave, 0.5)
        e(&lookY, t.lookY, 0.6); e(&earsBack, t.earsBack); e(&mouth, t.mouth, 1.5); e(&tilt, t.tilt); e(&climb, t.climb, 1.2)
        eyes = t.eyes
        tongue = t.tongue
    }
}

/// Something that can draw a pet. Each species (cat now; dog and parrot later) provides one.
protocol PetPainter {
    /// Draws with the origin on the ground under the pet's middle, facing +x, in points.
    func draw(in c: CGContext, pose: PetPose)
}

private func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}
private func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
/// Turns a world-space "straight down" offset into body space while dangling.
private func hang(_ v: CGPoint, _ dangle: CGFloat) -> CGPoint {
    let a = -dangle * 1.2
    return CGPoint(x: v.x * cos(a) - v.y * sin(a), y: v.x * sin(a) + v.y * cos(a))
}

/// A side-on cartoon cat, drawn from scratch every frame with Core Graphics.
struct CatPainter: PetPainter {
    let look: CatLook

    func draw(in c: CGContext, pose: PetPose) {
        c.saveGState()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        if pose.loaf > 0.5 {
            drawLoaf(c, pose)
        } else {
            if pose.dangle > 0.01 {
                // Held by the scruff: the whole body hangs down from the neck.
                c.translateBy(x: 14, y: 36)
                c.rotate(by: pose.dangle * 1.2)
                c.translateBy(x: -14, y: -36)
            }
            if pose.tilt != 0 {
                c.translateBy(x: 0, y: 22)
                c.rotate(by: pose.tilt)
                c.translateBy(x: 0, y: -22)
            }
            drawCat(c, pose)
        }
        c.restoreGState()
    }

    // MARK: Standing, walking, sitting, jumping …

    private func drawCat(_ c: CGContext, _ q: PetPose) {
        let l = look
        let T = (19 + l.fluff * 3) * l.bulk                  // body thickness
        let lift = q.arch * 7 - q.crouch * 7

        var hip = p(-16, 24 + lift)
        var shoulder = p(13, 25 + lift)
        hip = mix(hip, p(-11, 13), q.sit)
        shoulder = mix(shoulder, p(9, 31), q.sit)
        hip = mix(hip, p(-17, 30), q.stretch)
        shoulder = mix(shoulder, p(15, 13), q.stretch)
        // Clinging: body pressed low against the wall and stretched along it.
        hip = mix(hip, p(-18, 13), q.climb)
        shoulder = mix(shoulder, p(15, 15), q.climb)
        hip.x -= q.air * 3
        shoulder.x += q.air * 3
        let bob = sin(q.phase * .pi * 4) * 1.2 * min(q.gait, 1.5) * (1 - q.sit)
        hip.y += bob
        shoulder.y += bob

        // Head position (needed early for grooming).
        var neck = shoulder + p(6, 9)
        neck = mix(neck, shoulder + p(4, 12), q.sit)
        neck = mix(neck, shoulder + p(9, 2), q.stretch)
        neck = mix(neck, shoulder + p(8, 0), q.eat)
        neck.y -= q.arch * 3
        let R: CGFloat = 12 + l.round * 1.2
        var head = neck + p(6, 5 + q.lookY * 3)
        head = mix(head, neck + p(4, 1), q.groom)
        head = mix(head, shoulder + p(14, -4), q.eat)

        // Legs: paw positions.
        let stride = min(q.gait, 1) * 5.5 + max(0, q.gait - 1) * 6
        let raise = min(q.gait, 1) * 3.5 + max(0, q.gait - 1) * 3
        let legW: CGFloat = 6.5 * sqrt(l.bulk)
        func walkPaw(_ baseX: CGFloat, _ offset: CGFloat) -> CGPoint {
            let a = 2 * .pi * (q.phase + offset)
            return p(baseX + sin(a) * stride, max(0, cos(a)) * raise)
        }
        let groundY: CGFloat = 0
        func adjust(_ paw: CGPoint, attach: CGPoint, front: Bool) -> CGPoint {
            var r = paw
            r.y += groundY
            let airPaw = front ? attach + p(13, -15) : attach + p(-13, -13)
            r = mix(r, airPaw, q.air)
            r = mix(r, attach + hang(p(front ? 2 : -2, -17), q.dangle), q.dangle)
            return r
        }
        let backAttach = hip + p(1, -4)
        let frontAttach = shoulder + p(0, -5)

        var farBack = walkPaw(hip.x - 1, 0.5)
        var nearBack = walkPaw(hip.x + 1, 0)
        var farFront = walkPaw(shoulder.x + 3, 0)
        var nearFront = walkPaw(shoulder.x + 1, 0.5)
        // Sitting: back paws forward under the thigh, front paws straight down.
        farBack = mix(farBack, p(hip.x + 9, 1), q.sit)
        nearBack = mix(nearBack, p(hip.x + 12, 1), q.sit)
        farFront = mix(farFront, p(shoulder.x + 4, 0), q.sit)
        nearFront = mix(nearFront, p(shoulder.x + 2, 0), q.sit)
        // Stretching: front paws reach forward.
        farFront = mix(farFront, p(shoulder.x + 16, 0), q.stretch)
        nearFront = mix(nearFront, p(shoulder.x + 13, 0), q.stretch)
        farBack = adjust(farBack, attach: backAttach, front: false)
        nearBack = adjust(nearBack, attach: backAttach, front: false)
        farFront = adjust(farFront, attach: frontAttach, front: true)
        nearFront = adjust(nearFront, attach: frontAttach, front: true)
        nearFront = mix(nearFront, shoulder + p(17, 9), q.swat)
        if q.climb > 0.01 {
            // Climbing gait: each paw grips and slides back as the body pulls up past it,
            // then lets go and reaches up again. Diagonal pairs move together.
            func grip(_ off: CGFloat) -> (along: CGFloat, lift: CGFloat) {
                var u = (q.phase + off).truncatingRemainder(dividingBy: 1)
                if u < 0 { u += 1 }
                if u < 0.7 { return (1 - 2 * u / 0.7, 0) }
                let v = (u - 0.7) / 0.3
                return (-1 + 2 * v, sin(.pi * v) * 5)
            }
            let a = grip(0), b = grip(0.5)
            farFront = mix(farFront, p(shoulder.x + 11 + b.along * 11, b.lift), q.climb)
            nearFront = mix(nearFront, p(shoulder.x + 9 + a.along * 11, a.lift), q.climb)
            farBack = mix(farBack, p(hip.x + 7 + a.along * 8, a.lift * 0.6), q.climb)
            nearBack = mix(nearBack, p(hip.x + 5 + b.along * 8, b.lift * 0.6), q.climb)
        }
        nearFront = mix(nearFront, head + p(R * 0.7, -R * 0.75), q.groom)

        let farShade = shade(legColor, -0.18)

        // Far legs, behind the body.
        drawLeg(c, from: backAttach, to: farBack, width: legW, color: farShade)
        drawLeg(c, from: frontAttach, to: farFront, width: legW, color: farShade)

        drawTail(c, q, hip: hip, T: T)

        // Body.
        let ctrl = p((hip.x + shoulder.x) / 2, (hip.y + shoulder.y) / 2 + q.arch * 14 + 1)
        let spine = CGMutablePath()
        spine.move(to: hip)
        spine.addQuadCurve(to: shoulder, control: ctrl)
        let body = spine.copy(strokingWithWidth: T, lineCap: .round, lineJoin: .round, miterLimit: 2)
        c.addPath(body)
        c.setFillColor(l.base)
        c.fillPath()
        c.saveGState()
        c.addPath(body)
        c.clip()
        drawBodyMarkings(c, hip: hip, ctrl: ctrl, shoulder: shoulder, T: T)
        c.restoreGState()

        // Near thigh (shows when sitting), near legs.
        let haunch = max(q.sit, q.climb * 0.75)
        if haunch > 0.05 {
            let r = 10 * haunch * sqrt(l.bulk)
            c.setFillColor(shade(l.base, -0.04))
            c.fillEllipse(in: CGRect(x: hip.x - r + 2, y: hip.y - r * 0.9 - 1, width: r * 2, height: r * 1.9))
        }
        drawLeg(c, from: backAttach, to: nearBack, width: legW, color: legColor)
        drawLeg(c, from: frontAttach, to: nearFront, width: legW, color: legColor)

        // Tuxedo chest.
        if l.pattern == .tuxedo {
            c.setFillColor(l.belly)
            c.fillEllipse(in: CGRect(x: shoulder.x - 2, y: shoulder.y - 12, width: 12, height: 15))
        }

        if q.climb > 0.01 {
            // On the wall, the head turns back upright to look up the climb.
            c.saveGState()
            c.translateBy(x: head.x, y: head.y)
            c.rotate(by: -q.climb * 1.05)
            c.translateBy(x: -head.x, y: -head.y)
            drawHead(c, q, at: head, R: R)
            c.restoreGState()
        } else {
            drawHead(c, q, at: head, R: R)
        }
    }

    private var legColor: CGColor {
        look.pattern == .points ? look.marking : look.base
    }

    private func drawLeg(_ c: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, color: CGColor) {
        c.setStrokeColor(color)
        c.setLineWidth(width)
        c.move(to: a)
        c.addLine(to: b)
        c.strokePath()
        // A little paw, white on tuxedos.
        c.setFillColor(look.pattern == .tuxedo ? look.belly : color)
        c.fillEllipse(in: CGRect(x: b.x - width * 0.55, y: b.y - width * 0.42, width: width * 1.25, height: width * 0.85))
    }

    private func drawTail(_ c: CGContext, _ q: PetPose, hip: CGPoint, T: CGFloat) {
        let l = look
        let base = hip + p(-T * 0.3, 2)
        let wave = sin(q.time * 2.2) * q.tailWave
        // On a wall the tail hangs straight down (body-space "back"), swaying for balance.
        let ang = (-0.35 + (1.45 + 0.35) * q.tailUp + wave * 0.5) * (1 - q.climb)
            + (-0.05 + sin(q.time * 2.4) * 0.28) * q.climb
        let L: CGFloat = 28 + l.fluff * 6
        func dir(_ a: CGFloat) -> CGPoint { p(-cos(a), sin(a)) }
        var mid = base + p(dir(ang + 0.35).x * L * 0.55, dir(ang + 0.35).y * L * 0.55)
        var tip = base + p(dir(ang).x * L + 4 * q.tailUp, dir(ang).y * L)
        let wrap = max(0, min(1, q.sit * (1 - q.tailUp * 1.4)))
        mid = mix(mid, p(hip.x - 15, 1), wrap)
        tip = mix(tip, p(hip.x + 17, 3), wrap)
        mid = mix(mid, base + hang(p(-3, -12), q.dangle), q.dangle)
        tip = mix(tip, base + hang(p(-1, -28), q.dangle), q.dangle)
        let width = 5.5 + l.fluff * 5 + q.arch * 6
        let path = CGMutablePath()
        path.move(to: base)
        path.addQuadCurve(to: tip, control: mid)
        c.addPath(path)
        c.setStrokeColor(l.pattern == .points ? l.marking : l.base)
        c.setLineWidth(width)
        c.strokePath()
        if l.pattern == .tabby || l.pattern == .spots {
            c.addPath(path)
            c.setStrokeColor(l.marking)
            c.setLineWidth(width * 0.9)
            c.setLineDash(phase: 0, lengths: [2.5, 4])
            c.setLineCap(.butt)
            c.strokePath()
            c.setLineDash(phase: 0, lengths: [])
            c.setLineCap(.round)
        }
        if l.pattern == .calico {
            // Calico tails are patchy: an orange stretch and a dark tip.
            let tipPath = CGMutablePath()
            tipPath.move(to: mix(base, mid, 0.5))
            tipPath.addQuadCurve(to: tip, control: mid)
            c.addPath(tipPath)
            c.setStrokeColor(l.patch)
            c.setLineWidth(width)
            c.strokePath()
            c.setFillColor(l.marking)
            c.fillEllipse(in: CGRect(x: tip.x - width * 0.55, y: tip.y - width * 0.55, width: width * 1.1, height: width * 1.1))
        }
    }

    private func drawBodyMarkings(_ c: CGContext, hip: CGPoint, ctrl: CGPoint, shoulder: CGPoint, T: CGFloat) {
        let l = look
        func point(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return p(u * u * hip.x + 2 * u * t * ctrl.x + t * t * shoulder.x,
                     u * u * hip.y + 2 * u * t * ctrl.y + t * t * shoulder.y)
        }
        func normal(_ t: CGFloat) -> CGPoint {
            let dx = 2 * (1 - t) * (ctrl.x - hip.x) + 2 * t * (shoulder.x - ctrl.x)
            let dy = 2 * (1 - t) * (ctrl.y - hip.y) + 2 * t * (shoulder.y - ctrl.y)
            let m = max(0.001, hypot(dx, dy))
            return p(-dy / m, dx / m)
        }
        // Belly: a lighter band along the underside.
        let belly = CGMutablePath()
        belly.move(to: hip + p(0, -T * 0.42))
        belly.addQuadCurve(to: shoulder + p(0, -T * 0.42), control: ctrl + p(0, -T * 0.42))
        c.addPath(belly)
        c.setStrokeColor(l.belly)
        c.setLineWidth(T * (l.pattern == .tuxedo ? 0.7 : 0.45))
        c.strokePath()

        switch l.pattern {
        case .tabby:
            c.setStrokeColor(l.marking)
            c.setLineWidth(2.6)
            for i in 0..<6 {
                let t = 0.08 + CGFloat(i) * 0.16
                let a = point(t), n = normal(t)
                c.move(to: a + p(n.x * T * 0.55, n.y * T * 0.55))
                c.addLine(to: a + p(n.x * T * 0.02 - 1.5, n.y * T * 0.02))
                c.strokePath()
            }
        case .spots:
            c.setFillColor(l.marking)
            let spots: [(CGFloat, CGFloat)] = [(0.1, 0.3), (0.25, 0.05), (0.38, 0.32), (0.52, 0.1), (0.66, 0.34), (0.8, 0.08), (0.18, -0.15), (0.6, -0.12)]
            for (t, o) in spots {
                let a = point(t), n = normal(t)
                let q = a + p(n.x * T * o, n.y * T * o)
                c.fillEllipse(in: CGRect(x: q.x - 2.2, y: q.y - 1.6, width: 4.4, height: 3.2))
            }
        case .calico:
            c.setFillColor(l.patch)
            let a = point(0.22) + p(0, 4)
            c.fillEllipse(in: CGRect(x: a.x - 10, y: a.y - 7, width: 20, height: 15))
            c.setFillColor(l.marking)
            let b = point(0.72) + p(0, 5)
            c.fillEllipse(in: CGRect(x: b.x - 8, y: b.y - 6, width: 15, height: 12))
        case .points:
            // Siamese: the body darkens slightly toward the back.
            c.addPath({ let s = CGMutablePath(); s.move(to: hip + p(0, T * 0.3)); s.addQuadCurve(to: shoulder + p(0, T * 0.3), control: ctrl + p(0, T * 0.3)); return s }())
            c.setStrokeColor(mixColor(l.base, l.marking, 0.18))
            c.setLineWidth(T * 0.45)
            c.strokePath()
        case .solid, .tuxedo:
            break
        }
    }

    // MARK: Head

    private func drawHead(_ c: CGContext, _ q: PetPose, at h: CGPoint, R: CGFloat) {
        let l = look
        let earScale: CGFloat = l.ears == .big ? 1.35 : 1
        let back = q.earsBack

        func ear(_ b1: CGPoint, _ b2: CGPoint, _ tipUp: CGPoint, _ tipBack: CGPoint, color: CGColor) {
            let mid = p((b1.x + b2.x) / 2, (b1.y + b2.y) / 2)
            var tip = mix(tipUp, tipBack, back)
            tip = mid + p((tip.x - mid.x) * earScale, (tip.y - mid.y) * earScale)
            c.setFillColor(color)
            c.move(to: h + b1); c.addLine(to: h + tip); c.addLine(to: h + b2); c.closePath(); c.fillPath()
            // Inner ear.
            let i1 = mix(b1, tip, 0.25), i2 = mix(b2, tip, 0.25)
            let it = mix(mid, tip, 0.8)
            c.setFillColor(l.pattern == .points ? shade(l.marking, 0.15) : rgb(0xF0A8B0, 0.9))
            c.move(to: h + mix(i1, mid, 0.3)); c.addLine(to: h + it); c.addLine(to: h + mix(i2, mid, 0.3)); c.closePath(); c.fillPath()
            if l.ears == .tufted {
                c.setStrokeColor(shade(color, -0.2)); c.setLineWidth(1.2)
                c.move(to: h + tip); c.addLine(to: h + tip + p(0, 3.5)); c.strokePath()
            }
        }
        let earColor = l.pattern == .points ? l.marking : (l.pattern == .calico ? l.patch : l.base)
        if l.ears != .folded {
            ear(p(-R * 0.1, R * 0.85), p(R * 0.6, R * 0.55), p(R * 0.35, R * 1.5), p(-R * 0.3, R * 1.15), color: shade(earColor, -0.12))
            ear(p(-R * 0.8, R * 0.4), p(R * 0.05, R * 0.9), p(-R * 0.35, R * 1.55), p(-R * 1.15, R * 0.95), color: earColor)
        }

        // Cheek ruff for fluffy breeds.
        if l.fluff > 0.5 {
            c.setFillColor(l.base)
            for (dx, dy, r) in [(-0.55, -0.7, 0.45), (0.1, -0.85, 0.45), (-0.9, -0.3, 0.4)] as [(CGFloat, CGFloat, CGFloat)] {
                c.fillEllipse(in: CGRect(x: h.x + R * dx - R * r, y: h.y + R * dy - R * r, width: R * r * 2, height: R * r * 2))
            }
        }

        let headRect = CGRect(x: h.x - R * 1.08, y: h.y - R * 0.98, width: R * 2.16, height: R * 1.96)
        c.setFillColor(l.pattern == .calico ? l.base : l.base)
        c.fillEllipse(in: headRect)

        c.saveGState()
        c.addEllipse(in: headRect)
        c.clip()
        switch l.pattern {
        case .points:
            c.setFillColor(mixColor(l.marking, l.base, 0.15))
            c.fillEllipse(in: CGRect(x: h.x - R * 0.05, y: h.y - R * 0.85, width: R * 1.4, height: R * 1.25))
        case .calico:
            c.setFillColor(l.patch)
            c.fillEllipse(in: CGRect(x: h.x - R * 1.3, y: h.y - R * 0.1, width: R * 1.3, height: R * 1.3))
        case .tabby:
            c.setStrokeColor(l.marking); c.setLineWidth(1.8)
            for dx in [-0.25, 0.05, 0.35] as [CGFloat] {
                c.move(to: h + p(R * dx, R * 0.95)); c.addLine(to: h + p(R * dx + R * 0.05, R * 0.55)); c.strokePath()
            }
            c.move(to: h + p(-R * 0.95, R * 0.0)); c.addLine(to: h + p(-R * 0.45, R * 0.05)); c.strokePath()
        case .spots:
            c.setFillColor(l.marking)
            for (dx, dy) in [(-0.4, 0.5), (-0.7, 0.1), (0.0, 0.65)] as [(CGFloat, CGFloat)] {
                c.fillEllipse(in: CGRect(x: h.x + R * dx - 1.5, y: h.y + R * dy - 1.2, width: 3, height: 2.4))
            }
        default: break
        }
        if l.wrinkles {
            c.setStrokeColor(shade(l.base, -0.15)); c.setLineWidth(0.9)
            for dy in [0.55, 0.7] as [CGFloat] {
                c.move(to: h + p(-R * 0.2, R * dy)); c.addQuadCurve(to: h + p(R * 0.4, R * dy), control: h + p(R * 0.1, R * (dy + 0.08))); c.strokePath()
            }
        }
        c.restoreGState()

        if l.ears == .folded {
            c.setFillColor(shade(l.base, -0.12))
            let back = mix(p(-R * 0.35, R * 0.95), p(-R * 0.6, R * 0.8), q.earsBack)
            c.fillEllipse(in: CGRect(x: h.x + back.x - R * 0.35, y: h.y + back.y - R * 0.2, width: R * 0.7, height: R * 0.42))
        }

        // Muzzle.
        let muzzle = CGRect(x: h.x + R * 0.32, y: h.y - R * 0.68, width: R * 0.86, height: R * 0.66)
        let muzzleColor: CGColor = {
            switch l.pattern {
            case .points: return shade(l.marking, 0.08)
            case .tuxedo, .calico, .tabby, .spots: return l.belly
            default: return shade(l.base, 0.12)
            }
        }()
        c.setFillColor(muzzleColor)
        c.fillEllipse(in: muzzle)

        // Mouth (meow, hiss, yawn) and tongue (grooming, eating).
        if q.mouth > 0.05 {
            let mh = R * (0.08 + q.mouth * 0.24)
            c.setFillColor(rgb(0x5A1F2A))
            c.fillEllipse(in: CGRect(x: h.x + R * 0.62, y: h.y - R * 0.6 - mh / 2, width: R * 0.38, height: mh))
        }
        if q.tongue {
            c.setFillColor(rgb(0xF07C8C))
            c.fillEllipse(in: CGRect(x: h.x + R * 0.88, y: h.y - R * 0.78, width: R * 0.26, height: R * 0.2))
        }

        // Nose.
        c.setFillColor(l.nose)
        c.move(to: h + p(R * 0.98, -R * 0.06))
        c.addLine(to: h + p(R * 1.16, -R * 0.06))
        c.addLine(to: h + p(R * 1.1, -R * 0.2))
        c.closePath()
        c.fillPath()

        // Eyes: the near eye, and a little of the far one for a three-quarter look.
        let closedByBlink = q.blink > 0.6
        let state: EyeState = closedByBlink && (q.eyes == .open || q.eyes == .wide) ? .closed : q.eyes
        let ink = rgb(0x1C1A1E)
        if state == .open || state == .wide || state == .narrow {
            c.saveGState()
            c.addEllipse(in: headRect)
            c.clip()
            drawEye(c, at: h + p(R * 0.92, R * 0.14), R: R * 0.62, state: state)
            c.restoreGState()
        }
        drawEye(c, at: h + p(R * 0.3, R * 0.12), R: R, state: state)

        // Angry brow.
        if q.eyes == .narrow {
            c.setStrokeColor(ink); c.setLineWidth(1.3)
            c.move(to: h + p(R * 0.05, R * 0.42)); c.addLine(to: h + p(R * 0.5, R * 0.28)); c.strokePath()
        }

        // Whiskers.
        c.setStrokeColor(l.base == rgb(0xF7F3EC) ? rgb(0xB9B2A8, 0.8) : rgb(0xF4F1EA, 0.75))
        c.setLineWidth(0.6)
        for (dy, ey) in [(-0.3, -0.05), (-0.38, -0.32), (-0.45, -0.58)] as [(CGFloat, CGFloat)] {
            c.move(to: h + p(R * 0.95, R * dy)); c.addLine(to: h + p(R * 1.75, R * ey)); c.strokePath()
        }
    }

    private func drawEye(_ c: CGContext, at e: CGPoint, R: CGFloat, state: EyeState) {
        let ink = rgb(0x1C1A1E)
        switch state {
        case .closed:
            c.setStrokeColor(ink); c.setLineWidth(1.3)
            c.move(to: e + p(-R * 0.2, 0)); c.addQuadCurve(to: e + p(R * 0.2, 0), control: e + p(0, -R * 0.14)); c.strokePath()
        case .happy:
            c.setStrokeColor(ink); c.setLineWidth(1.4)
            c.move(to: e + p(-R * 0.2, -R * 0.04)); c.addQuadCurve(to: e + p(R * 0.2, -R * 0.04), control: e + p(0, R * 0.2)); c.strokePath()
        case .open, .wide, .narrow:
            let wide = state == .wide
            let rx = R * (wide ? 0.25 : 0.21), ry = R * (state == .narrow ? 0.13 : (wide ? 0.29 : 0.26))
            c.setFillColor(look.eye)
            c.fillEllipse(in: CGRect(x: e.x - rx, y: e.y - ry, width: rx * 2, height: ry * 2))
            let px = R * (wide ? 0.15 : 0.07), py = ry * 0.85
            c.setFillColor(ink)
            c.fillEllipse(in: CGRect(x: e.x - px + R * 0.03, y: e.y - py, width: px * 2, height: py * 2))
            c.setFillColor(rgb(0xFFFFFF, 0.9))
            let hr = R * 0.06
            c.fillEllipse(in: CGRect(x: e.x + R * 0.05 - hr, y: e.y + ry * 0.35 - hr, width: hr * 2, height: hr * 2))
            c.setStrokeColor(rgb(0x000000, 0.35)); c.setLineWidth(0.6)
            c.strokeEllipse(in: CGRect(x: e.x - rx, y: e.y - ry, width: rx * 2, height: ry * 2))
        }
    }

    // MARK: Curled up asleep

    private func drawLoaf(_ c: CGContext, _ q: PetPose) {
        let l = look
        let breathe = 1 + 0.035 * sin(q.time * 1.8)
        let rx: CGFloat = 25 * l.bulk + l.fluff * 3, ry: CGFloat = (13 + l.fluff * 2) * breathe
        let body = CGRect(x: -2 - rx, y: 0, width: rx * 2, height: ry * 2)
        c.setFillColor(l.base)
        c.fillEllipse(in: body)
        c.saveGState()
        c.addEllipse(in: body)
        c.clip()
        switch l.pattern {
        case .tabby:
            c.setStrokeColor(l.marking); c.setLineWidth(2.6)
            for i in 0..<5 {
                let x = -20 + CGFloat(i) * 8
                c.move(to: p(x, ry * 2)); c.addQuadCurve(to: p(x - 2, ry * 0.9), control: p(x + 3, ry * 1.5)); c.strokePath()
            }
        case .spots:
            c.setFillColor(l.marking)
            for (x, y) in [(-18, 16), (-8, 20), (2, 15), (-12, 9), (8, 22)] as [(CGFloat, CGFloat)] {
                c.fillEllipse(in: CGRect(x: x, y: y * breathe, width: 4.4, height: 3.2))
            }
        case .calico:
            c.setFillColor(l.patch)
            c.fillEllipse(in: CGRect(x: -26, y: 8, width: 22, height: 16))
            c.setFillColor(l.marking)
            c.fillEllipse(in: CGRect(x: -2, y: 14, width: 15, height: 12))
        case .points:
            c.setFillColor(mixColor(l.base, l.marking, 0.2))
            c.fillEllipse(in: CGRect(x: -rx, y: ry * 1.1, width: rx * 1.6, height: ry))
        case .tuxedo:
            c.setFillColor(l.belly)
            c.fillEllipse(in: CGRect(x: 4, y: -4, width: 22, height: 14))
        case .solid:
            break
        }
        c.restoreGState()

        // Tail wrapped around the front.
        let tail = CGMutablePath()
        tail.move(to: p(-rx + 2, 6))
        tail.addQuadCurve(to: p(14, 3), control: p(-8, -4))
        c.addPath(tail)
        c.setStrokeColor(l.pattern == .points ? l.marking : l.base)
        c.setLineWidth(5.5 + l.fluff * 5)
        c.strokePath()

        // Tucked front paws and the head resting on them.
        c.setFillColor(l.pattern == .points ? l.marking : (l.pattern == .tuxedo ? l.belly : l.base))
        c.fillEllipse(in: CGRect(x: 14, y: 0, width: 10, height: 6))
        var pose = q
        pose.lookY = -0.6
        drawHead(c, pose, at: p(15, 15 * breathe), R: 11.5 + l.round)
    }
}
