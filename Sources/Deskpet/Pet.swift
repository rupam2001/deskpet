import AppKit

/// What the pet does and why: moods, activities, walking, jumping, the house, treats.
/// Species-neutral apart from the poses it asks for; the Stage draws and plays sounds.
final class Pet {
    enum Mode { case grounded, airborne, carried, inHouse, entering, emerging, climbing }
    enum Act { case idle, sit, sleep, walk, run, groom, stretch, yawn, watch, chase, eat, crouch, land, hiss, petted, swat, meow, startled, fall, play }
    enum PlayStyle { case follow, circle, spin }
    enum Purpose { case wander, home, treat, call, inspect }
    enum Entrance { case calm, happy, curious, angry, treat }

    struct Goal { var platformID: Int; var x: CGFloat; var purpose: Purpose; var run = false }

    struct Treat {
        var pos: CGPoint
        var vel: CGVector = .zero
        var platformID: Int?
        var frame: CGRect?
        var noticed = false
    }

    /// Testing hook: a pretend cursor position.
    static var debugCursor: CGPoint?
    private var mouse: CGPoint { Pet.debugCursor ?? NSEvent.mouseLocation }

    unowned let stage: Stage
    let world: World

    // Body
    var pos = CGPoint.zero
    var vel = CGVector.zero
    var facing: CGFloat = 1
    var mode: Mode = .inHouse
    var act: Act = .idle
    var pose = PetPose()
    private var phase: CGFloat = 0
    private var actT: Double = 0
    private var actDur: Double = 0
    private var platformID = 0
    private var standFrame: CGRect?
    private var walkTarget: CGFloat = 0
    private var goal: Goal?
    private var hop: Hop?
    private var zoomLegs = 0
    private var plannedJump = false
    private var fallStartY: CGFloat = 0
    private var climb: Hop?
    private var climbFrame: CGRect?
    private var treatFails = 0
    private var climbLeaping = false

    // Playing with the cursor
    private var playStyle: PlayStyle = .follow
    private var playUntil: Double = 0
    private var playCooldown: Double = 5
    private var playSide: CGFloat = 1
    private var playGait: CGFloat = 0
    private var spinFlipAt: Double = 0
    private var pounceAt: Double = 0
    private var lastCursor = NSEvent.mouseLocation
    private var cursorVel = CGVector.zero
    private var cursorMovedAt: Double = -100
    private var sulkUntil: Double = 0
    private var perkUntil: Double = 0

    // Reminders: while one is active the pet nags until it's petted.
    private(set) var activeReminder: Reminder?
    private var nagAt: Double = 0
    private var reminderGap: Double = 0
    private var pendingVoice: (cmd: VoiceCommand, expires: Double)?

    // "Come here": keep coming toward the cursor while it keeps moving.
    private var summonUntil: Double = 0
    private var summonStart: Double = 0
    private var summonReplan: Double = 0
    private var summonGoal: (id: Int, x: CGFloat)?
    /// Pulling up over the top edge: from, to, progress 0…1.
    private var mantle: (from: CGPoint, to: CGPoint, t: CGFloat, platformID: Int)?

    // Mood, 0…1
    var energy: CGFloat = 0.85
    var affection: CGFloat = 0.6
    var annoyance: CGFloat = 0

    // House
    var asleepInHouse = false
    private var houseTime: Double = 1.5
    private var transition: CGFloat = 0
    private var entrance: Entrance = .happy
    private var houseRest = false

    // Interaction history
    private var knocks: [Double] = []
    private var pets: [Double] = []
    private var lastPet: Double = -100

    var treat: Treat?

    private var time: Double = 0
    private var blinkAt: Double = 2
    private var nextZ: Double = 0
    private var later: [(Double, () -> Void)] = []

    var scale: CGFloat = 1

    init(stage: Stage, world: World) {
        self.stage = stage
        self.world = world
    }

    private var level: CGFloat { Settings.shared.activity.level }
    private var houseVisible: Bool { world.doorX != nil }
    private func rand(_ r: ClosedRange<Double>) -> Double { Double.random(in: r) }
    private func chance(_ p: CGFloat) -> Bool { CGFloat.random(in: 0..<1) < p }
    private func after(_ seconds: Double, _ f: @escaping () -> Void) { later.append((time + seconds, f)) }

    var isHidden: Bool { mode == .inHouse }
    /// 0…1 while going in or coming out of the house.
    var doorProgress: CGFloat { mode == .entering ? transition : (mode == .emerging ? 1 - transition : (mode == .inHouse ? 1 : 0)) }

    // MARK: - Start

    func start() {
        if houseVisible {
            mode = .inHouse
            asleepInHouse = false
            houseTime = 1.2
            entrance = .happy
        } else {
            drop(at: CGPoint(x: world.screen.midX, y: world.screen.midY))
        }
    }

    func drop(at p: CGPoint) {
        pos = p
        vel = .zero
        mode = .airborne
        plannedJump = false
        fallStartY = p.y
        setAct(.fall, 10)
    }

    // MARK: - Tick

    func tick(dt: Double) {
        time += dt
        pose.time = CGFloat(time)

        let due = later.filter { $0.0 <= time }
        later.removeAll { $0.0 <= time }
        due.forEach { $0.1() }

        updateMood(dt)
        trackCursor(dt)
        if let r = activeReminder {
            // Deleted from the menu while nagging: stop quietly.
            if !Reminders.shared.contains(r.id) { activeReminder = nil; summonUntil = 0; stage.clearReminder() }
        } else if time >= reminderGap, mode != .carried, let next = Reminders.shared.nextDue() {
            startReminder(next)
        }
        if let p = pendingVoice {
            if time > p.expires { pendingVoice = nil }
            else if mode == .grounded || mode == .inHouse { pendingVoice = nil; hearVoice(p.cmd) }
        }
        updateTreat(dt)

        switch mode {
        case .inHouse: houseTick(dt)
        case .entering, .emerging: doorTick(dt)
        case .carried: actT += dt
        case .airborne: airTick(dt)
        case .grounded: groundTick(dt)
        case .climbing: climbTick(dt)
        }

        applyPose(dt)
        SoundEngine.shared.setPurring(mode == .grounded && act == .petted)
    }

    /// While summoned, follow the cursor: across windows too, running when it's far.
    private func summonTick(plat: Platform) {
        guard time < summonUntil || activeReminder != nil else {
            if summonGoal != nil || summonStart > 0 && act == .sit && actDur == 999 {
                summonGoal = nil
                summonStart = 0
                if act == .sit && actDur == 999 { setAct(.sit, rand(2...4)) }
            }
            return
        }
        // Keep the summon alive as long as the cursor keeps moving (up to 45 s in all).
        if time - cursorMovedAt < 0.6 { summonUntil = max(summonUntil, min(time + 5, summonStart + 45)) }
        let busy: Set<Act> = [.crouch, .land, .startled, .fall, .eat, .hiss, .swat, .petted, .play, .groom, .yawn, .stretch]
        guard !busy.contains(act), time >= summonReplan else { return }
        summonReplan = time + 0.3
        let c = mouse
        var target = world.platform(below: c)
        if target.id != platformID,
           world.nextHop(from: plat, x: pos.x, to: target, goalX: target.clamp(c.x)) == nil {
            target = world.ground   // can't get up there: wait on the floor beneath it
        }
        let side: CGFloat = pos.x < c.x ? -1 : 1
        let tx = target.clamp(c.x + side * 34 * scale, inset: 8)
        let moved = summonGoal.map { $0.id != target.id || abs($0.x - tx) > 55 * scale } ?? true
        let dx = abs(tx - pos.x)
        let sameLevel = target.id == platformID
        if sameLevel && dx < 22 * scale && hop == nil {
            // Close enough: face the cursor and wait.
            if act == .walk || act == .run { goal = nil; setAct(.sit, 999) }
            facing = c.x >= pos.x ? 1 : -1
            summonGoal = (target.id, tx)
            return
        }
        guard moved || act == .sit || act == .idle || act == .watch else { return }
        summonGoal = (target.id, tx)
        go(Goal(platformID: target.id, x: tx, purpose: .call, run: dx > 140 * scale || !sameLevel))
    }

    /// The name was just heard: perk up right away, before any command arrives.
    func perkUp() {
        perkUntil = time + 1.6
        switch mode {
        case .inHouse:
            stage.doorEmote("👂")
        case .grounded:
            facing = mouse.x >= pos.x ? 1 : -1
            stage.emote("👂")
            if act == .sleep { setAct(.sit, 2) }
        default:
            stage.emote("👂")
        }
    }

    private func trackCursor(_ dt: Double) {
        let c = mouse
        let d = CGFloat(max(dt, 0.001))
        let v = CGVector(dx: (c.x - lastCursor.x) / d, dy: (c.y - lastCursor.y) / d)
        cursorVel = CGVector(dx: cursorVel.dx * 0.8 + v.dx * 0.2, dy: cursorVel.dy * 0.8 + v.dy * 0.2)
        if hypot(c.x - lastCursor.x, c.y - lastCursor.y) > 0.5 { cursorMovedAt = time }
        lastCursor = c
    }

    private var cursorSpeed: CGFloat { hypot(cursorVel.dx, cursorVel.dy) }

    /// Is the cursor close enough to the cat to be a toy?
    private func cursorNearby(_ c: CGPoint, reach: CGFloat) -> Bool {
        abs(c.x - pos.x) < reach * scale && c.y > pos.y - 25 * scale && c.y < pos.y + 150 * scale
    }

    private func startPlay() {
        goal = nil
        hop = nil
        zoomLegs = 0
        let r = CGFloat.random(in: 0..<1)
        playStyle = r < 0.55 ? .follow : (r < 0.85 ? .circle : .spin)
        playSide = chance(0.5) ? 1 : -1
        playUntil = time + rand(7...14) * Double(min(1.4, level))
        spinFlipAt = time
        setAct(.play, 999)
        if chance(0.6) { stage.emote(["❗", "😸", "♪"].randomElement()!) }
    }

    private func endPlay() {
        playUntil = 0
        playCooldown = time + rand(8...16)
        playGait = 0
        if chance(0.4) { stage.emote(chance(0.5) ? "❤️" : "😸") }
        setAct(chance(0.5) ? .sit : .groom, rand(2...4))
    }

    private func playTick(_ dt: Double, on plat: Platform) {
        let s = scale
        let c = mouse
        let idle = time - cursorMovedAt
        if time > playUntil || idle > 3 || !cursorNearby(c, reach: 600) { return endPlay() }

        var target = pos.x
        switch playStyle {
        case .spin:
            // Chasing its own tail for a moment, then back to the cursor.
            if time >= spinFlipAt {
                facing = -facing
                spinFlipAt = time + 0.17
            }
            playGait = 1
            phase += CGFloat(dt) * 2.2
            if actT > 1.6 { playStyle = .follow }
            return
        case .follow:
            // Stay just behind the cursor as it moves; settle under it when it stops.
            let behind: CGFloat = abs(cursorVel.dx) > 40 ? (cursorVel.dx > 0 ? -1 : 1) : (pos.x < c.x ? -1 : 1)
            target = c.x + behind * 30 * s
        case .circle:
            // Runs past the cursor, turns, and runs back, round and round.
            target = c.x + playSide * 60 * s
            if abs(pos.x - plat.clamp(target)) < 6 { playSide = -playSide }
        }
        target = plat.clamp(target, inset: 6)
        let dx = target - pos.x
        let far = abs(dx) > 50 * s
        let speed: CGFloat = far ? 250 * s : 120 * s
        if abs(dx) > 3 {
            facing = dx > 0 ? 1 : -1
            pos.x += facing * min(abs(dx), speed * CGFloat(dt))
            phase += CGFloat(dt) * speed / (far ? 75 * s : 38 * s)
            playGait = far ? 2 : 1
        } else {
            playGait = 0
            facing = c.x >= pos.x ? 1 : -1
        }

        // Pounce when the cursor hovers just above.
        let above = c.y - pos.y
        if playStyle == .follow, time > pounceAt, abs(c.x - pos.x) < 60 * s,
           above > 55 * s, above < 220, idle < 0.6 || chance(0.02) {
            pounceAt = time + rand(1.5...3)
            let g: CGFloat = 2400
            let rise = max(30, above - 25 * s)
            vel = CGVector(dx: (c.x - pos.x) * 2, dy: sqrt(2 * g * rise))
            mode = .airborne
            plannedJump = true
            fallStartY = pos.y
            standFrame = nil
            setAct(.fall, 10)
            act = .play
            if chance(0.3) { stage.sound(.chirp, gain: 0.6) }
        }
    }

    private func updateMood(_ dt: Double) {
        let d = CGFloat(dt)
        switch (mode, act) {
        case (.inHouse, _) where asleepInHouse: energy += d * 0.03
        case (_, .sleep): energy += d * 0.022
        case (_, .run), (_, .chase): energy -= d * 0.02 / level
        case (_, .walk): energy -= d * 0.006 / level
        default: energy -= d * 0.0025 / level
        }
        energy = min(1, max(0, energy))
        annoyance = max(0, annoyance - d * 0.018)
        affection += (0.5 - affection) * d * 0.004
    }

    // MARK: - Activities

    private func setAct(_ a: Act, _ duration: Double) {
        act = a
        actT = 0
        actDur = duration
    }

    private var current: Platform? { world.platform(id: platformID, near: pos.x) }

    /// Picks something new to do.
    func decide() {
        goal = nil
        hop = nil
        guard mode == .grounded else { return }
        if activeReminder != nil { return setAct(.sit, 0.5) }
        // A treat lying around beats everything else.
        if let t = treat, t.platformID != nil, act != .eat, treatFails < 2 {
            act = .idle
            return chaseTreat()
        }
        let lvl = Double(level)
        let e = Double(energy)
        let cursor = mouse
        let cursorNear = hypot(cursor.x - pos.x, cursor.y - pos.y) < 420

        var options: [(Double, () -> Void)] = [
            (1.0, { self.setAct(.sit, self.rand(3...8) / lvl) }),
            (0.7, { self.setAct(.idle, self.rand(1.5...4)) }),
            (1.4 * lvl, { self.wander() }),
            (1.2 * lvl * (0.3 + e), { self.explore() }),
            (0.55, { self.setAct(.groom, self.rand(3...6)) }),
            ((1 - e) * 2.4 / lvl, { self.setAct(.sleep, self.rand(25...70) / lvl) }),
            (0.22, { self.setAct(.yawn, 1.6) }),
            (0.22, { self.setAct(.stretch, 2.2) }),
            (0.3, { self.meow() }),
        ]
        if e > 0.45 { options.append((0.3 * lvl, { self.zoomies() })) }
        if houseVisible { options.append((0.35 + (1 - e) * 0.9, { self.goHome(rest: false) })) }
        if cursorNear {
            options.append((1.0, { self.setAct(.watch, self.rand(3...7)) }))
            options.append((0.5 * lvl * e, { self.setAct(.chase, self.rand(4...8)) }))
        }
        let total = options.reduce(0) { $0 + $1.0 }
        var r = Double.random(in: 0..<total)
        for (w, f) in options {
            r -= w
            if r < 0 { f(); return }
        }
        options[0].1()
    }

    private func wander() {
        guard let p = current else { return decide() }
        let x = p.clamp(pos.x + CGFloat.random(in: -300...300), inset: 20)
        go(Goal(platformID: p.id, x: x, purpose: .wander, run: wantsToRun))
    }

    /// Sometimes a trip is a dash: more often when playful and full of energy.
    private var wantsToRun: Bool { chance(min(0.7, 0.15 + 0.3 * level * energy)) }

    private func explore() {
        let others = world.platforms.filter { $0.id != platformID && $0.width > 70 }
        guard let p = others.randomElement() else { return wander() }
        go(Goal(platformID: p.id, x: p.clamp(CGFloat.random(in: p.x0...p.x1), inset: 25), purpose: .wander, run: wantsToRun))
    }

    private func zoomies() {
        zoomLegs = Int.random(in: 2...4)
        stage.emote("❗")
        zoomLeg()
    }

    private func zoomLeg() {
        guard let p = current else { return decide() }
        zoomLegs -= 1
        let far = abs(pos.x - p.x0) > abs(pos.x - p.x1) ? p.x0 : p.x1
        walkTo(p.clamp(far, inset: 20), run: true)
    }

    private func meow() {
        setAct(.meow, 1.4)
        stage.sound(.meow)
        if chance(0.4) { stage.emote(["♪", "💬", "😺"].randomElement()!) }
    }

    func goHome(rest: Bool) {
        if activeReminder != nil { return }
        guard let door = world.doorX else { return }
        houseRest = rest
        if mode == .inHouse { return }
        if mode != .grounded { after(1.0) { self.goHome(rest: rest) }; return }
        go(Goal(platformID: 0, x: door, purpose: .home))
    }

    /// Head somewhere, walking and jumping as needed.
    private func go(_ g: Goal) {
        goal = g
        pursue()
    }

    private func pursue() {
        guard let g = goal, mode == .grounded, let here = current else { return }
        guard let dest = world.platform(id: g.platformID, near: g.x, slack: 30)
                ?? world.platforms.filter({ $0.id == g.platformID }).min(by: { abs($0.clamp(g.x) - g.x) < abs($1.clamp(g.x) - g.x) }) else {
            goal = nil
            return decide()
        }
        let gx = dest.clamp(g.x, inset: 4)
        goal?.x = gx
        if dest.id == here.id && dest.x0 == here.x0 {
            hop = nil
            walkTo(gx, run: (g.run && distance(to: gx) > 90) || (g.purpose == .treat && distance(to: gx) > 200))
            return
        }
        if let h = world.nextHop(from: here, x: pos.x, to: dest, goalX: gx) {
            hop = h
            walkTo(h.takeoffX, run: g.run || g.purpose == .treat)
        } else {
            if g.purpose == .treat {
                treatFails += 1
                if treatFails >= 2 { stage.sound(.meow) }
            }
            goal = nil
            stage.emote(g.purpose == .treat && treatFails >= 2 ? "😿" : "❓")
            setAct(.sit, 3)
        }
    }

    private func distance(to x: CGFloat) -> CGFloat { abs(x - pos.x) }

    private func walkTo(_ x: CGFloat, run: Bool = false) {
        walkTarget = x
        setAct(run ? .run : .walk, 60)
    }

    private func arrived() {
        if let h = hop, let wall = h.climbWallX {
            hop = nil
            startClimb(h, wall: wall)
            return
        }
        if let h = hop {
            facing = h.landX >= pos.x ? 1 : -1
            setAct(.crouch, 0.3)
            return
        }
        if zoomLegs > 0 { return zoomLeg() }
        guard let g = goal else { return setAct(.idle, rand(0.8...2.5)) }
        goal = nil
        switch g.purpose {
        case .home:
            enterHouse()
        case .treat:
            if let t = treat, t.platformID == platformID, abs(t.pos.x - pos.x) < 60 * scale {
                facing = t.pos.x >= pos.x ? 1 : -1
                setAct(.eat, 2.4)
                for i in 0..<3 { after(0.3 + Double(i) * 0.7) { self.stage.sound(.crunch) } }
            } else if treat != nil {
                chaseTreat()
            } else {
                setAct(.idle, 1)
            }
        case .call:
            facing = mouse.x >= pos.x ? 1 : -1
            if time < summonUntil {
                // Wait beside the cursor; the summon keeps an eye on it.
                setAct(.sit, 999)
                if chance(0.5) { meow() }
            } else {
                meow()
            }
        case .inspect:
            setAct(.sit, rand(2...4))
            stage.emote("❓")
        case .wander:
            setAct(chance(0.5) ? .sit : .idle, rand(1.5...4))
        }
    }

    // MARK: - Ground

    private func groundTick(_ dt: Double) {
        actT += dt
        // Ride along with the window underneath.
        if platformID != 0 {
            guard let f = world.frames[platformID], let old = standFrame else { return fall() }
            let dx = f.minX - old.minX, dy = f.maxY - old.maxY
            if abs(dx) > 70 || abs(dy) > 70 {
                vel = CGVector(dx: dx * 12, dy: max(0, dy) * 12)
                return fall()
            }
            pos.x += dx
            pos.y = f.maxY
            walkTarget += dx
            if let g = goal, g.platformID == platformID { goal?.x = g.x + dx }
            if let h = hop { hop?.takeoffX = h.takeoffX + dx }
            standFrame = f
        }
        guard let plat = current else { return fall() }
        pos.y = plat.y

        let s = scale
        summonTick(plat: plat)
        nagTick(plat: plat)
        // A wiggling cursor nearby is irresistible.
        let calm: Set<Act> = [.idle, .sit, .walk, .run, .watch, .groom, .stretch, .yawn, .meow, .chase]
        if act != .play, activeReminder == nil, time > playCooldown, cursorSpeed > 120, time - cursorMovedAt < 0.2,
           cursorNearby(mouse, reach: 140) {
            if calm.contains(act) && goal?.purpose != .treat && goal?.purpose != .home {
                startPlay()
            } else if act == .sleep && chance(0.01) {
                stage.emote("❗")
                startPlay()
            }
        }
        switch act {
        case .play:
            playTick(dt, on: plat)
        case .walk, .run:
            let speed = (act == .run ? 230 : 62) * s * (act == .walk ? (0.8 + 0.3 * level) : 1)
            let target = plat.clamp(walkTarget)
            let dx = target - pos.x
            if abs(dx) > 0.5 { facing = dx > 0 ? 1 : -1 }
            let step = min(abs(dx), speed * CGFloat(dt))
            pos.x += facing * step
            phase += CGFloat(dt) * speed / (act == .run ? 75 * s : 38 * s)
            if abs(target - pos.x) < 0.6 {
                if abs(walkTarget - target) > 2 && hop == nil && goal != nil {
                    // The platform shrank under the goal: think again.
                    pursue()
                } else {
                    arrived()
                }
            }
        case .crouch:
            if actT >= actDur { launch() }
        case .watch:
            let c = mouse
            facing = c.x >= pos.x ? 1 : -1
            if actT >= actDur { decide() }
        case .chase:
            let c = mouse
            let near = c.y > plat.y - 30 && c.y < plat.y + 160 && abs(c.x - pos.x) < 600
            if !near || actT >= actDur { return decide() }
            let tx = plat.clamp(c.x - 26 * s * (c.x >= pos.x ? 1 : -1))
            let dx = tx - pos.x
            facing = c.x >= pos.x ? 1 : -1
            if abs(dx) > 8 {
                let speed = 200 * s
                pos.x += (dx > 0 ? 1 : -1) * min(abs(dx), speed * CGFloat(dt))
                phase += CGFloat(dt) * speed / (75 * s)
            } else if Int(actT * 3) % 3 == 0 && actT.truncatingRemainder(dividingBy: 0.333) < dt {
                // Batting at the cursor.
                pose.swat = 1
            }
        case .eat:
            if actT >= actDur {
                treat = nil
                stage.treatEaten()
                affection = min(1, affection + 0.2)
                annoyance = max(0, annoyance - 0.3)
                stage.emote("❤️", say: ["Yum!", "Delicious!", "Thank you!"].randomElement()!)
                stage.sound(.chirp)
                setAct(.sit, rand(2...4))
            }
        case .sleep:
            if time >= nextZ {
                nextZ = time + 1.8
                stage.floatUp("z", at: CGPoint(x: pos.x + facing * 14 * s, y: pos.y + 32 * s), emoji: false)
            }
            if actT >= actDur {
                setAct(.stretch, 2.2)
            }
        case .hiss:
            if actT >= actDur {
                // Storm off somewhere else.
                if let p = current {
                    let away = pos.x + (world.houseOnRight ? -1 : 1) * CGFloat.random(in: 150...350)
                    go(Goal(platformID: p.id, x: p.clamp(away, inset: 20), purpose: .wander))
                } else { decide() }
            }
        case .stretch:
            if actT >= actDur { decide() }
        default:
            if actT >= actDur { decide() }
        }

        // A treat on the same level catches the eye.
        if let t = treat, !t.noticed, t.platformID != nil, act != .eat, activeReminder == nil {
            treat?.noticed = true
            after(0.3) { self.chaseTreat() }
        }
    }

    // MARK: - Jumping and falling

    private func launch() {
        guard let h = hop else { return decide() }
        hop = nil
        let g: CGFloat = 2400
        let p0 = pos, p1 = CGPoint(x: h.landX, y: h.landing.y)
        let apex = max(p0.y, p1.y) + 26 + abs(p1.x - p0.x) * 0.12
        let vy = sqrt(2 * g * max(1, apex - p0.y))
        let t = vy / g + sqrt(2 * max(0, apex - p1.y) / g)
        vel = CGVector(dx: (p1.x - p0.x) / max(0.1, t), dy: vy)
        if abs(vel.dx) > 1 { facing = vel.dx > 0 ? 1 : -1 }
        mode = .airborne
        plannedJump = true
        fallStartY = pos.y
        standFrame = nil
        setAct(.idle, 10)
        if p1.y > p0.y + 60 && chance(0.3) { stage.sound(.chirp, gain: 0.6) }
    }

    private func startClimb(_ h: Hop, wall: CGFloat) {
        guard let f = world.frames[h.landing.id] else { return decide() }
        climb = h
        climbFrame = f
        facing = wall > pos.x ? 1 : -1
        pos.x = wall - facing * 22 * scale
        mode = .climbing
        standFrame = nil
        setAct(.walk, 60)
        if chance(0.3) { stage.sound(.chirp, gain: 0.5) }
    }

    private func climbTick(_ dt: Double) {
        actT += dt
        guard let h = climb, let f = world.frames[h.landing.id], let old = climbFrame else {
            climb = nil
            mantle = nil
            return fall()
        }
        if var m = mantle {
            // Hauling itself over the edge onto the window top.
            let shift = CGPoint(x: f.minX - old.minX, y: f.maxY - old.maxY)
            climbFrame = f
            m.from.x += shift.x; m.from.y += shift.y; m.to.x += shift.x; m.to.y += shift.y
            m.t = min(1, m.t + CGFloat(dt) / 0.45)
            let e = m.t * m.t * (3 - 2 * m.t)
            // Up first, then over.
            let up = min(1, e * 1.6), over = max(0, (e - 0.3) / 0.7)
            pos = CGPoint(x: m.from.x + (m.to.x - m.from.x) * over, y: m.from.y + (m.to.y - m.from.y) * up)
            mantle = m
            if m.t >= 1 {
                mantle = nil
                climb = nil
                if let p = world.platform(id: m.platformID, near: pos.x, slack: 30) {
                    pos = CGPoint(x: p.clamp(pos.x, inset: 4), y: p.y)
                    fallStartY = p.y
                    plannedJump = true
                    land(on: p)
                } else {
                    fall()
                }
            }
            return
        }
        // Hang on while the window moves (unless it's yanked away).
        let dx = f.minX - old.minX, dy = f.maxY - old.maxY
        if abs(dx) > 70 || abs(dy) > 70 { climb = nil; return fall() }
        pos.x += dx
        pos.y += dy
        climbFrame = f
        // Below the window's bottom edge there's nothing to hold: leap up to it first.
        climbLeaping = pos.y < f.minY + 4
        if climbLeaping {
            pos.y += 700 * CGFloat(dt)
        } else {
            // Pulls come in surges, two per stride, as each pair of paws pushes.
            let base = 120 * scale
            let surge = 0.3 + 1.4 * pow(sin(2 * .pi * phase), 2)
            pos.y += base * surge * CGFloat(dt)
            phase += CGFloat(dt) * base / (30 * scale)
        }
        if pos.y + 40 * scale >= f.maxY {
            mantle = (from: pos, to: CGPoint(x: h.landX, y: f.maxY), t: 0, platformID: h.landing.id)
            if chance(0.25) { stage.sound(.chirp, gain: 0.5) }
        }
    }

    private func fall() {
        mode = .airborne
        plannedJump = false
        fallStartY = pos.y
        standFrame = nil
        hop = nil
        setAct(.fall, 10)
        if chance(0.5) { stage.emote("❗") }
    }

    private func airTick(_ dt: Double) {
        actT += dt
        let g: CGFloat = 2400
        let y0 = pos.y
        vel.dy -= g * CGFloat(dt)
        pos.x += vel.dx * CGFloat(dt)
        pos.y += vel.dy * CGFloat(dt)
        let sx = world.screen
        if pos.x < sx.minX + 20 { pos.x = sx.minX + 20; vel.dx = abs(vel.dx) * 0.3 }
        if pos.x > sx.maxX - 20 { pos.x = sx.maxX - 20; vel.dx = -abs(vel.dx) * 0.3 }
        if pos.y > sx.maxY - 40 { pos.y = sx.maxY - 40; vel.dy = min(0, vel.dy) }
        guard vel.dy <= 0 else { return }
        if let p = world.landing(x: pos.x, from: y0, to: pos.y) {
            land(on: p)
        } else if pos.y <= sx.minY {
            var gp = world.ground
            gp.x0 = sx.minX + 20
            gp.x1 = sx.maxX - 20
            land(on: gp)
            // Landed past the door: walk out from in front of the house.
            if let d = world.doorX, !world.ground.contains(pos.x) {
                walkTarget = d
                setAct(.walk, 60)
                if goal == nil { goal = Goal(platformID: 0, x: d + (world.houseOnRight ? -40 : 40), purpose: .wander) }
            }
        }
    }

    private func land(on p: Platform) {
        let drop = fallStartY - p.y
        pos.y = p.y
        vel = .zero
        mode = .grounded
        platformID = p.id
        standFrame = p.isGround ? nil : world.frames[p.id]
        if !plannedJump && drop > 260 {
            setAct(.startled, 0.9)
            stage.sound(.mew)
            annoyance = min(1, annoyance + 0.1)
        } else {
            setAct(.land, 0.22)
        }
        stage.sound(.thud, gain: min(1, 0.25 + Float(drop) / 900))
        after(act == .startled ? 0.9 : 0.22) { [weak self] in
            guard let self, self.mode == .grounded, self.act == .land || self.act == .startled else { return }
            if self.time < self.playUntil { self.setAct(.play, 999) }
            else if self.goal != nil { self.pursue() } else if self.zoomLegs > 0 { self.zoomLeg() } else { self.decide() }
        }
    }

    // MARK: - The house

    private func enterHouse() {
        mode = .entering
        transition = 0
        facing = world.houseOnRight ? 1 : -1
        setAct(.walk, 10)
    }

    private func doorTick(_ dt: Double) {
        transition = min(1, transition + CGFloat(dt) / 0.7)
        phase += CGFloat(dt) * 1.6
        guard let door = world.doorX else {
            mode = .grounded
            return decide()
        }
        // Coming out, take a few steps clear of the doorway.
        let out: CGFloat = world.houseOnRight ? -1 : 1
        let step = mode == .emerging ? out * 34 * scale * transition : 0
        pos = CGPoint(x: door + step, y: world.screen.minY)
        guard transition >= 1 else { return }
        if mode == .entering {
            mode = .inHouse
            asleepInHouse = houseRest || energy < 0.5 || chance(0.35)
            houseTime = asleepInHouse ? rand(30...90) / Double(level) : rand(8...25)
            houseRest = false
        } else {
            mode = .grounded
            platformID = 0
            standFrame = nil
            facing = world.houseOnRight ? -1 : 1
            switch entrance {
            case .angry:
                setAct(.hiss, 1.8)
                stage.emote("💢", say: ["Hsss! Who knocked?!", "Grrr!", "I was busy!"].randomElement()!)
                stage.sound(.hiss)
            case .happy:
                setAct(.sit, 2)
                stage.emote("❤️")
                stage.sound(.chirp)
            case .curious:
                setAct(.sit, 2.5)
                stage.emote(["❓", "❗"].randomElement()!)
                stage.sound(.mew)
            case .treat:
                chaseTreat()
            case .calm:
                if chance(0.5) { setAct(.stretch, 2.2) } else { wander() }
            }
        }
    }

    private func houseTick(_ dt: Double) {
        guard houseVisible else { return emerge(.calm) }
        if activeReminder != nil { asleepInHouse = false; return emerge(.happy) }
        houseTime -= dt
        if asleepInHouse && time >= nextZ {
            nextZ = time + 2.2
            stage.floatUp("z", at: stage.doorPoint(dy: 20), emoji: false)
        }
        if houseTime <= 0 {
            if asleepInHouse { asleepInHouse = false; houseTime = rand(1.5...4); return }
            emerge(.calm)
        }
    }

    func emerge(_ how: Entrance) {
        guard mode == .inHouse else { return }
        if world.doorX == nil {
            mode = .grounded
            pos = CGPoint(x: world.screen.midX, y: world.screen.minY)
            platformID = 0
            return decide()
        }
        asleepInHouse = false
        entrance = how
        mode = .emerging
        transition = 0
        facing = world.houseOnRight ? -1 : 1
        act = .walk
    }

    /// Someone knocked on the house.
    func knock() {
        knocks.append(time)
        knocks.removeAll { time - $0 > 8 }
        let recent = CGFloat(knocks.count - 1)
        stage.shakeHouse()
        stage.sound(.knock)
        switch mode {
        case .inHouse:
            if asleepInHouse {
                if chance(0.45 - recent * 0.12) {
                    annoyance = min(1, annoyance + 0.15)
                    after(0.5) { self.stage.doorEmote("💤") }
                    return
                }
                annoyance = min(1, annoyance + 0.25 + recent * 0.1)
                asleepInHouse = false
                let angry = chance(0.15 + annoyance * 0.8)
                after(0.5) { self.stage.doorEmote(angry ? "💢" : "❗", say: angry ? "WHO DARES WAKE ME?!" : ["Huh? Who's there?", "Mmh? Coming…"].randomElement()!) }
                after(1.3) { self.emerge(angry ? .angry : (self.chance(0.5) ? .happy : .curious)) }
            } else {
                if annoyance > 0.7 || chance(0.15) {
                    // Not coming out, and says so.
                    annoyance = min(1, annoyance + 0.15)
                    after(0.4) { self.stage.doorEmote("💢", say: ["Not coming out!", "Go away!", "Busy!"].randomElement()!); self.stage.sound(.hiss, gain: 0.5) }
                    houseTime = max(houseTime, 6)
                    return
                }
                let angry = chance(annoyance * 0.6)
                after(0.4) { self.stage.doorEmote(angry ? "💢" : (self.chance(0.5) ? "❗" : "♪"), say: angry ? "Go away!" : ["Coming!", "Who is it?", "Coming…"].randomElement()!) }
                after(0.9) { self.emerge(angry ? .angry : (self.chance(0.6) ? .curious : .happy)) }
            }
        case .grounded:
            if act == .sleep {
                setAct(.startled, 0.9)
                stage.emote("❗")
                annoyance = min(1, annoyance + 0.1)
                after(1) { if self.mode == .grounded { self.decide() } }
                return
            }
            guard let d = world.doorX else { return }
            facing = d >= pos.x ? 1 : -1
            stage.emote("❓", say: ["Who's there?", "Someone's knocking…", "Did you hear that?"].randomElement()!)
            if chance(0.6) {
                let x = d + (world.houseOnRight ? -45 : 45) * scale
                after(0.6) { self.go(Goal(platformID: 0, x: x, purpose: .inspect)) }
            } else {
                setAct(.watch, 2)
            }
        default:
            break
        }
    }

    // MARK: - People

    func petted() {
        if let r = activeReminder, mode != .inHouse, mode != .entering, mode != .emerging {
            return dismissReminder(r)
        }
        pets.append(time)
        pets.removeAll { time - $0 > 10 }
        guard mode == .grounded else { return }
        if act == .sleep {
            if chance(0.35) {
                annoyance = min(1, annoyance + 0.2)
                stage.emote("💢")
                setAct(.startled, 0.9)
                return
            }
            stage.emote("❗")
        }
        if annoyance > 0.65 || (pets.count > 7 && chance(0.45)) {
            setAct(.swat, 0.9)
            pose.swat = 0
            stage.emote("💢")
            stage.sound(.hiss, gain: 0.6)
            annoyance = min(1, annoyance + 0.2)
            return
        }
        affection = min(1, affection + 0.06)
        annoyance = max(0, annoyance - 0.04)
        goal = nil
        hop = nil
        zoomLegs = 0
        setAct(.petted, 2.6)
        stage.hearts()
        if time - lastPet > 3 && chance(0.3) { stage.sound(.chirp, gain: 0.7) }
        lastPet = time
    }

    func startCarry() {
        guard mode == .grounded || mode == .airborne || mode == .climbing else { return }
        climb = nil
        mantle = nil
        mode = .carried
        goal = nil
        hop = nil
        zoomLegs = 0
        standFrame = nil
        setAct(.idle, 0)
        stage.sound(.mew)
        if annoyance > 0.5 { stage.emote("💢") } else if chance(0.4) { stage.emote(["❓", "😾", "❗"].randomElement()!) }
    }

    func moveCarried(to p: CGPoint) {
        guard mode == .carried else { return }
        pos = p
    }

    func endCarry(velocity: CGVector) {
        guard mode == .carried else { return }
        vel = CGVector(dx: max(-1400, min(1400, velocity.dx)), dy: max(-1400, min(1400, velocity.dy)))
        if abs(vel.dx) > 30 { facing = vel.dx > 0 ? 1 : -1 }
        mode = .airborne
        plannedJump = true
        fallStartY = pos.y
        setAct(.fall, 10)
    }

    /// Come to the spot under the cursor.
    func call(run: Bool = false) {
        summonStart = time
        summonUntil = time + 14
        summonGoal = nil
        summonReplan = 0
        let c = mouse
        let p = world.platform(below: c)
        let goalHere = Goal(platformID: p.id, x: p.clamp(c.x, inset: 20), purpose: .call, run: run)
        switch mode {
        case .inHouse:
            emerge(.curious)
            after(1.4) { self.go(goalHere) }
        case .grounded:
            zoomLegs = 0
            go(goalHere)
        default:
            after(0.8) { if self.mode == .grounded { self.go(goalHere) } }
        }
    }

    // MARK: - Treats

    func dropTreat(at p: CGPoint) {
        treat = Treat(pos: p)
        treatFails = 0
    }

    private func updateTreat(_ dt: Double) {
        guard var t = treat else { return }
        if let id = t.platformID {
            // Lying on something: move with its window, fall if it goes.
            if id != 0 {
                guard let f = world.frames[id], let old = t.frame, world.platform(id: id, near: t.pos.x) != nil else {
                    t.platformID = nil
                    t.frame = nil
                    treat = t
                    return
                }
                t.pos.x += f.minX - old.minX
                t.pos.y = f.maxY
                t.frame = f
            }
        } else {
            let y0 = t.pos.y
            t.vel.dy -= 2000 * CGFloat(dt)
            t.pos.y += t.vel.dy * CGFloat(dt)
            if let p = world.landing(x: t.pos.x, from: y0, to: t.pos.y) {
                t.pos.y = p.y
                t.platformID = p.id
                t.frame = p.isGround ? nil : world.frames[p.id]
                t.noticed = false
                t.vel = .zero
            } else if t.pos.y <= world.screen.minY {
                t.pos.y = world.screen.minY
                t.platformID = 0
                t.noticed = false
                t.vel = .zero
            }
        }
        treat = t
        if mode == .inHouse, t.platformID != nil, !t.noticed {
            treat?.noticed = true
            after(0.6) {
                self.stage.doorEmote("❗")
                self.asleepInHouse = false
            }
            after(1.2) { self.emerge(.treat) }
        }
    }

    private func chaseTreat() {
        guard let t = treat, let id = t.platformID, mode == .grounded else { return }
        if act == .eat { return }
        stage.emote("❗", say: ["Fish!!", "Is that for me?!", "Treat!"].randomElement()!)
        let dir: CGFloat = t.pos.x >= pos.x ? 1 : -1
        go(Goal(platformID: id, x: t.pos.x - dir * 24 * scale, purpose: .treat))
    }

    // MARK: - Reminders

    /// A new reminder from the menu or from voice. Two at the same minute? The later one is refused.
    func addReminder(_ text: String, due: Date) {
        guard due > Date().addingTimeInterval(3) else {
            stage.say("That time has already passed! ⏰")
            stage.sound(.mew)
            return
        }
        switch Reminders.shared.add(text, due: due) {
        case .added(let r):
            stage.say("Okay! I'll remind you \(Reminders.when(r.due)): \(r.text)")
            stage.sound(.chirp)
        case .conflict(let other):
            stage.say("No! I'm already reminding you about “\(other.text)” at \(Reminders.clock(other.due)). Pick another time!")
            stage.sound(.hiss, gain: 0.6)
            annoyance = min(1, annoyance + 0.05)
            if mode == .grounded, act != .sleep, act != .petted { setAct(.hiss, 1.4) }
        }
    }

    private func startReminder(_ r: Reminder) {
        activeReminder = r
        nagAt = time + 1.0
        goal = nil
        hop = nil
        zoomLegs = 0
        playUntil = 0
        summonStart = time
        summonGoal = nil
        summonReplan = 0
        stage.showReminder(r.text)
        stage.sound(.meow)
        switch mode {
        case .inHouse:
            asleepInHouse = false
        case .grounded:
            if act == .sleep || act == .hiss || act == .petted { setAct(.startled, 0.6) } else { setAct(.sit, 0.3) }
        default:
            break
        }
    }

    /// Hopping, swatting and meowing at the user until they pet the cat.
    private func nagTick(plat: Platform) {
        guard activeReminder != nil, time >= nagAt else { return }
        let busy: Set<Act> = [.crouch, .land, .startled, .fall, .eat, .petted, .hiss, .swat, .meow]
        guard !busy.contains(act) else { return }
        // Only once it has reached the user's cursor; until then it's running over.
        guard abs(mouse.x - pos.x) < 230 * scale else { return }
        nagAt = time + rand(1.0...2.0)
        facing = mouse.x >= pos.x ? 1 : -1
        let r = CGFloat.random(in: 0..<1)
        if r < 0.62 {
            hopForAttention()
        } else if r < 0.82 {
            setAct(.swat, 0.9)
            if chance(0.5) { stage.sound(.mew) }
        } else {
            setAct(.meow, 1.4)
            stage.sound(.meow)
        }
    }

    private func hopForAttention() {
        vel = CGVector(dx: CGFloat.random(in: -35...35), dy: CGFloat.random(in: 640...820))
        mode = .airborne
        plannedJump = true
        fallStartY = pos.y
        standFrame = nil
        setAct(.fall, 10)
        if chance(0.5) { stage.sound(chance(0.5) ? .mew : .chirp, gain: 0.8) }
    }

    private func dismissReminder(_ r: Reminder) {
        Reminders.shared.remove(r.id)
        activeReminder = nil
        summonUntil = 0
        reminderGap = time + 3
        stage.clearReminder()
        affection = min(1, affection + 0.1)
        annoyance = max(0, annoyance - 0.25)
        stage.sound(.chirp)
        if mode == .grounded {
            goal = nil
            hop = nil
            setAct(.petted, 2.6)
            stage.hearts()
        }
        stage.say(["Okay okay, you got it! ❤️", "There. Happy now? ❤️", "Reminder delivered! ❤️", "Thank you for listening! ❤️"].randomElement()!)
    }

    // MARK: - Voice

    /// Something the user said, addressed to the pet by name.
    func hearVoice(_ cmd: VoiceCommand) {
        if activeReminder != nil {
            stage.sound(.mew, gain: 0.6)
            return
        }
        // Cats don't always listen, especially grumpy ones. Treats and praise always get through.
        let ignore = cmd != .treat && cmd != .praise && chance(0.1 + annoyance * 0.45 - affection * 0.05)
        switch mode {
        case .inHouse:
            if ignore || (asleepInHouse && cmd != .come && cmd != .treat && chance(0.5)) {
                stage.doorEmote(asleepInHouse ? "💤" : "😼")
                return
            }
            switch cmd {
            case .home, .sleep, .sit:
                stage.doorEmote("💤")
                asleepInHouse = true
                houseTime = max(houseTime, 30)
            case .name:
                stage.doorEmote("❓", say: ["Hm? Who's there?", "Yes?", "Mew?"].randomElement()!)
                asleepInHouse = false
                if chance(0.45) { after(0.8) { self.emerge(.curious) } }
            case .scold:
                stage.doorEmote("😿")
            default:
                stage.doorEmote(cmd == .treat ? "😻" : "❗", say: cmd == .treat ? "Treat?! Coming!" : "Coming!")
                asleepInHouse = false
                after(0.7) { self.emerge(.happy) }
                if cmd == .come || cmd == .treat { after(1.9) { if self.mode == .grounded { self.call(run: true) } } }
            }
            return
        case .airborne, .climbing, .entering, .emerging:
            // Busy for a moment: answer as soon as it has landed (or gives up after a while).
            pendingVoice = (cmd, time + 8)
            return
        case .carried:
            stage.emote(cmd == .praise ? "❤️" : "❓")
            return
        case .grounded:
            break
        }
        if ignore {
            stage.emote(act == .sleep ? "💤" : ["😼", "…"].randomElement()!)
            return
        }
        let wasAsleep = act == .sleep
        if cmd != .come { summonUntil = 0 }
        goal = nil
        hop = nil
        zoomLegs = 0
        playUntil = 0
        switch cmd {
        case .name:
            facing = mouse.x >= pos.x ? 1 : -1
            setAct(.meow, 1.4)
            stage.sound(.mew)
            stage.emote(wasAsleep ? "❗" : (chance(0.5) ? "❗" : "❓"), say: ["Yes?", "Mew?", "You called?", "Hm? Yes?"].randomElement()!)
        case .come, .treat:
            stage.emote(cmd == .treat ? "😻" : "❗", say: cmd == .treat ? "Treat?! Coming!" : ["Coming!", "On my way!", "Coming…"].randomElement()!)
            if wasAsleep { setAct(.stretch, 1.2); after(1.2) { self.call(run: true) } } else { call(run: true) }
        case .home:
            stage.emote("🏠", say: ["Okay, nap time…", "Going home!", "Fine, off to bed…"].randomElement()!)
            goHome(rest: true)
        case .sit:
            stage.speakIfOn(["Okay, sitting.", "Sitting!", "Staying put."].randomElement()!)
            setAct(.sit, rand(6...10))
        case .sleep:
            setAct(.sleep, rand(30...60) / Double(level))
            stage.emote("💤", say: "Zzz… goodnight.")
        case .play:
            stage.emote("😸", say: ["Zoomies!!", "Race you!", "Wheee!"].randomElement()!)
            zoomies()
        case .jump:
            if world.platforms.contains(where: { $0.id != platformID }) { stage.speakIfOn("Up I go!"); explore() } else { stage.emote("❓", say: "Nowhere to jump…"); setAct(.sit, 2) }
        case .praise:
            affection = min(1, affection + 0.15)
            annoyance = max(0, annoyance - 0.1)
            setAct(.petted, 2.4)
            stage.hearts()
            stage.speakIfOn(["Purrr…", "Aww, thank you!", "I know~"].randomElement()!)
        case .scold:
            affection = max(0, affection - 0.05)
            sulkUntil = time + 5
            stage.emote("😿", say: ["Sorry…", "I didn't mean to…", "Meep…"].randomElement()!)
            setAct(.sit, 5)
        }
    }

    /// Testing hook: start an activity by name.
    func forceAct(_ name: String) {
        goal = nil
        hop = nil
        zoomLegs = 0
        switch name {
        case "sleep": setAct(.sleep, 40)
        case "groom": setAct(.groom, 5)
        case "stretch": setAct(.stretch, 2.2)
        case "yawn": setAct(.yawn, 1.6)
        case "hiss": setAct(.hiss, 2.5); stage.emote("💢"); stage.sound(.hiss)
        case "watch": setAct(.watch, 6)
        case "meow": meow()
        case "swat": setAct(.swat, 1.5)
        default: setAct(.sit, 6)
        }
    }

    // MARK: - Pose

    private func applyPose(_ dt: Double) {
        var t = PetPose()
        t.time = CGFloat(time)
        t.tailUp = 0.6
        t.tailWave = 0.25
        let u = actDur > 0 ? CGFloat(min(1, actT / actDur)) : 0
        let c = mouse

        switch mode {
        case .airborne:
            t.air = vel.dy > 0 ? 1 : 0.75
            t.tilt = max(-0.45, min(0.45, vel.dy / 1800))
            t.tailUp = 0.35
            t.eyes = plannedJump ? .open : .wide
            t.earsBack = plannedJump ? 0 : 0.5
        case .carried:
            t.dangle = 1
            t.tailUp = 0.1
            t.tailWave = 0.6
            t.eyes = annoyance > 0.5 ? .narrow : (affection > 0.7 ? .happy : .wide)
            t.earsBack = annoyance > 0.5 ? 0.8 : 0.2
        case .entering, .emerging:
            t.gait = 1
            t.tailUp = 0.85
        case .climbing:
            if climbLeaping {
                t.air = 1
                t.tilt = 0.9
                t.tailUp = 0.3
            } else if let m = mantle {
                // Rolling from the wall onto the ledge.
                t.climb = 1 - m.t
                t.tilt = .pi / 2 * (1 - m.t)
                t.crouch = m.t * 0.8
                t.tailUp = 0.4
            } else {
                t.climb = 1
                t.tilt = .pi / 2
                t.tailUp = 0.2
                t.earsBack = 0.25
                t.lookY = 0.1
            }
        case .inHouse:
            t.loaf = 1
            t.eyes = .closed
        case .grounded:
            switch act {
            case .walk:
                t.gait = 1
                t.tailUp = 0.8
            case .run:
                t.gait = 2
                t.tailUp = 0.35
                t.earsBack = 0.25
            case .idle:
                t.tailUp = 0.7
                t.lookY = 0.15 * sin(CGFloat(time) * 0.7)
            case .sit, .meow:
                t.sit = 1
                t.tailUp = 0.15
                if act == .meow { t.mouth = actT < 0.7 ? sin(.pi * CGFloat(actT / 0.7)) : 0; t.lookY = 0.4 }
            case .sleep:
                t.loaf = 1
                t.eyes = .closed
            case .groom:
                t.sit = 1
                t.tailUp = 0.1
                t.groom = 0.75 + 0.25 * sin(CGFloat(time) * 9)
                t.eyes = .closed
                t.tongue = sin(CGFloat(time) * 9) > 0.3
            case .stretch:
                t.stretch = u < 0.75 ? 1 : 0
                t.tailUp = 0.95
                t.eyes = .closed
                t.mouth = u > 0.2 && u < 0.6 ? 0.8 : 0
            case .yawn:
                t.sit = 1
                t.mouth = sin(.pi * u)
                t.eyes = .closed
                t.lookY = 0.5 * sin(.pi * u)
                t.tailUp = 0.15
            case .watch:
                t.sit = 1
                t.tailUp = 0.2
                t.tailWave = 0.9
                t.lookY = max(-1, min(1, (c.y - (pos.y + 40 * scale)) / 250))
                t.eyes = .wide
            case .chase:
                let near = abs(c.x - pos.x) < 45 * scale
                t.gait = near ? 0 : 2
                t.crouch = near ? 0.5 : 0
                t.swat = near && sin(CGFloat(time) * 11) > 0.3 ? 1 : 0
                t.lookY = max(-1, min(1, (c.y - (pos.y + 30 * scale)) / 150))
                t.eyes = .wide
                t.tailUp = 0.45
                t.tailWave = 1
            case .eat:
                t.eat = 1
                t.sit = 0.3
                t.eyes = .closed
                t.mouth = sin(CGFloat(time) * 12) > 0 ? 0.35 : 0
                t.tailUp = 0.75
            case .play:
                let near = abs(c.x - pos.x) < 45 * scale && c.y - pos.y < 110 * scale
                t.gait = playGait
                t.crouch = playGait == 0 ? (near ? 0.45 : 0.25) : 0
                t.swat = playGait == 0 && near && sin(CGFloat(time) * 10) > 0.4 ? 1 : 0
                t.lookY = max(-1, min(1, (c.y - (pos.y + 35 * scale)) / 150))
                t.eyes = .wide
                t.tailUp = playStyle == .spin ? 0.7 : 0.5
                t.tailWave = 1.1
                t.earsBack = 0.15
            case .crouch:
                t.crouch = 1
                t.tailUp = 0.3
                t.lookY = hop.map { $0.landing.y > pos.y + 20 ? 0.8 : -0.4 } ?? 0
            case .land:
                t.crouch = 0.7
                t.tailUp = 0.5
            case .hiss:
                t.arch = 1
                t.earsBack = 1
                t.mouth = 1
                t.eyes = .narrow
                t.tailUp = 0.95
                t.tailWave = 0
            case .petted:
                t.sit = 1
                t.eyes = .happy
                t.tailUp = 0.85
                t.tailWave = 0.5
                t.lookY = 0.35
            case .swat:
                t.swat = u < 0.5 ? 1 : 0
                t.earsBack = 0.9
                t.eyes = .narrow
                t.mouth = 0.6
                t.tailUp = 0.6
                t.tailWave = 1.2
            case .startled:
                t.arch = 0.55
                t.eyes = .wide
                t.earsBack = 0.5
                t.tailUp = 0.9
            case .fall:
                t.air = 0.75
                t.eyes = .wide
            }
        }

        // Just heard its name: ears up, eyes wide, looking at you.
        if time < perkUntil && mode == .grounded && act != .sleep && t.gait == 0 {
            t.eyes = .wide
            t.earsBack = 0
            t.lookY = 0.35
            t.tailUp = 0.85
            t.tailWave = 0.6
        }

        // Told off: ears flat, tail down for a while.
        if time < sulkUntil && mode == .grounded {
            t.earsBack = 0.9
            t.tailUp = min(t.tailUp, 0.1)
            t.tailWave = 0.05
            t.lookY = -0.4
        }

        // Eyes blink now and then.
        if time >= blinkAt {
            pose.blink = 1
            if time >= blinkAt + 0.12 {
                pose.blink = 0
                blinkAt = time + rand(2...6)
            }
        }
        let swat = pose.swat
        pose.ease(toward: t, rate: CGFloat(dt) * 10)
        if act == .chase { pose.swat = max(pose.swat, swat * 0.85) }
        pose.phase = phase.truncatingRemainder(dividingBy: 1)
    }
}
