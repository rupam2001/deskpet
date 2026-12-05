import AppKit

/// Something the pet can stand on: the visible part of a window's top edge, or the ground.
struct Platform {
    /// Window number, or 0 for the ground.
    let id: Int
    var y: CGFloat
    var x0: CGFloat
    var x1: CGFloat
    var isGround: Bool { id == 0 }
    var width: CGFloat { x1 - x0 }
    func contains(_ x: CGFloat, slack: CGFloat = 0) -> Bool { x >= x0 - slack && x <= x1 + slack }
    func clamp(_ x: CGFloat, inset: CGFloat = 0) -> CGFloat {
        let a = x0 + min(inset, width / 2), b = x1 - min(inset, width / 2)
        return min(max(x, a), b)
    }
}

/// A jump from one platform to another.
struct Hop {
    var takeoffX: CGFloat
    var landing: Platform
    var landX: CGFloat
    /// Set when the way up is climbing the side of the landing window: the wall's x.
    var climbWallX: CGFloat? = nil
}

/// The desktop as the pet sees it: window tops to stand on and the floor at the bottom.
final class World {
    private(set) var screen: CGRect
    private(set) var visibleTop: CGFloat
    /// Where the ground ends at the house (nil when the house is hidden).
    var doorX: CGFloat?
    var houseOnRight = true

    private(set) var platforms: [Platform] = []
    private(set) var frames: [Int: CGRect] = [:]
    private var generation = -1
    private var doorKey: CGFloat? = -1

    static let maxJumpUp: CGFloat = 320
    static let maxGapUp: CGFloat = 230
    static let maxGapDown: CGFloat = 330

    init(screen: NSScreen) {
        self.screen = screen.frame
        self.visibleTop = screen.visibleFrame.maxY
    }

    func updateScreen(_ s: NSScreen) {
        screen = s.frame
        visibleTop = s.visibleFrame.maxY
        generation = -1
    }

    var ground: Platform {
        var g = Platform(id: 0, y: screen.minY, x0: screen.minX + 24, x1: screen.maxX - 24)
        if let d = doorX {
            if houseOnRight { g.x1 = d } else { g.x0 = d }
        }
        return g
    }

    func update(now: CFTimeInterval) {
        let tracker = WindowTracker.shared
        tracker.poll(now: now)
        guard tracker.generation != generation || doorKey != doorX else { return }
        generation = tracker.generation
        doorKey = doorX
        rebuild(tracker.windows)
    }

    private func rebuild(_ wins: [WindowTracker.Window]) {
        var result = [ground]
        var fr: [Int: CGRect] = [:]
        for (i, w) in wins.enumerated() {
            let f = w.frame
            fr[w.id] = f
            let y = f.maxY
            // Nothing tucked under the menu bar, off this screen, or barely off the floor.
            guard y < visibleTop - 36, y > screen.minY + 70,
                  f.maxX > screen.minX + 40, f.minX < screen.maxX - 40 else { continue }
            var segs: [(CGFloat, CGFloat)] = [(max(f.minX, screen.minX) + 10, min(f.maxX, screen.maxX) - 10)]
            // Cut away whatever windows in front of this one hide.
            for j in 0..<i {
                let g = wins[j].frame
                guard g.minY - 3 <= y, g.maxY + 3 >= y else { continue }
                let c0 = g.minX - 8, c1 = g.maxX + 8
                segs = segs.flatMap { s -> [(CGFloat, CGFloat)] in
                    if c1 <= s.0 || c0 >= s.1 { return [s] }
                    var out: [(CGFloat, CGFloat)] = []
                    if c0 > s.0 { out.append((s.0, c0)) }
                    if c1 < s.1 { out.append((c1, s.1)) }
                    return out
                }
            }
            for s in segs where s.1 - s.0 >= 50 {
                result.append(Platform(id: w.id, y: y, x0: s.0, x1: s.1))
            }
        }
        platforms = result
        frames = fr
    }

    /// The segment of window `id` under x, if it's still visible.
    func platform(id: Int, near x: CGFloat, slack: CGFloat = 6) -> Platform? {
        if id == 0 { return ground }
        return platforms.first { $0.id == id && $0.contains(x, slack: slack) }
    }

    /// The highest platform directly below a point.
    func platform(below p: CGPoint) -> Platform {
        var best = ground
        for pl in platforms where !pl.isGround && pl.contains(p.x) && pl.y <= p.y + 2 && pl.y > best.y {
            best = pl
        }
        return best
    }

    /// The platform a falling body lands on as it moves from `y0` down to `y1` at `x`.
    func landing(x: CGFloat, from y0: CGFloat, to y1: CGFloat) -> Platform? {
        var best: Platform?
        for pl in platforms where pl.contains(x) && y0 >= pl.y - 0.5 && y1 <= pl.y {
            if best == nil || pl.y > best!.y { best = pl }
        }
        return best
    }

    // MARK: Route planning

    /// A side of window `b` the pet can climb from `a`: the wall's x and which way it faces (-1 left side, 1 right side).
    func climbSide(from a: Platform, to b: Platform, nearX: CGFloat) -> (wall: CGFloat, side: CGFloat)? {
        guard !b.isGround, let f = frames[b.id], b.y - a.y > 40, f.minY <= a.y + World.maxJumpUp + 100 else { return nil }
        var sides: [(CGFloat, CGFloat)] = []
        if abs(b.x0 - (max(f.minX, screen.minX) + 10)) < 1, a.contains(f.minX - 26) { sides.append((f.minX, -1)) }
        if abs(b.x1 - (min(f.maxX, screen.maxX) - 10)) < 1, a.contains(f.maxX + 26) { sides.append((f.maxX, 1)) }
        return sides.min { abs($0.0 - nearX) < abs($1.0 - nearX) }.map { (wall: $0.0, side: $0.1) }
    }

    private func reachable(_ a: Platform, _ b: Platform) -> Bool {
        let dy = b.y - a.y
        if dy > World.maxJumpUp { return climbSide(from: a, to: b, nearX: a.x0) != nil }
        let gap = max(0, max(a.x0, b.x0) - min(a.x1, b.x1))
        return dy > 8 ? gap <= World.maxGapUp : gap <= World.maxGapDown
    }

    private func same(_ a: Platform, _ b: Platform) -> Bool {
        a.id == b.id && a.x0 == b.x0
    }

    /// The first jump on the shortest route from `from` (standing at x) to `to` (aiming for goalX).
    func nextHop(from: Platform, x: CGFloat, to: Platform, goalX: CGFloat) -> Hop? {
        let nodes = platforms
        guard let s = nodes.firstIndex(where: { same($0, from) }),
              let t = nodes.firstIndex(where: { same($0, to) }) else {
            // Not in the list (e.g. the window just changed): try a direct jump.
            return reachable(from, to) ? hop(from, to, nearX: x, aim: goalX) : nil
        }
        var parent = [Int](repeating: -1, count: nodes.count)
        parent[s] = s
        var queue = [s]
        var head = 0
        while head < queue.count {
            let a = queue[head]; head += 1
            if a == t { break }
            for b in nodes.indices where parent[b] == -1 && reachable(nodes[a], nodes[b]) {
                parent[b] = a
                queue.append(b)
            }
        }
        guard parent[t] != -1 else { return nil }
        var step = t
        while parent[step] != s { step = parent[step] }
        let next = nodes[step]
        return hop(from, next, nearX: x, aim: step == t ? goalX : nil)
    }

    /// Where to take off from `a` and land on `b`.
    func hop(_ a: Platform, _ b: Platform, nearX: CGFloat, aim: CGFloat?) -> Hop {
        if b.y - a.y > World.maxJumpUp, let c = climbSide(from: a, to: b, nearX: nearX) {
            // Climb the window's side, then step onto its top.
            return Hop(takeoffX: a.clamp(c.wall + c.side * 24, inset: 2), landing: b,
                       landX: b.clamp(c.wall - c.side * 26, inset: 4), climbWallX: c.wall)
        }
        let o0 = max(a.x0, b.x0), o1 = min(a.x1, b.x1)
        if o1 - o0 > 30 {
            if b.y > a.y {
                // Up onto something overhead: run up underneath and spring.
                let land = b.clamp(aim ?? nearX, inset: 18)
                let dir: CGFloat = land >= nearX ? 1 : -1
                let take = a.clamp(min(max(land - dir * 45, o0 - 40), o1 + 40), inset: 8)
                return Hop(takeoffX: take, landing: b, landX: land)
            }
            // Down onto something below that overlaps: step off an edge if there's room.
            var options: [Hop] = []
            if b.x0 < a.x0 - 30 { options.append(Hop(takeoffX: a.x0 + 6, landing: b, landX: max(b.x0 + 12, a.x0 - 40))) }
            if b.x1 > a.x1 + 30 { options.append(Hop(takeoffX: a.x1 - 6, landing: b, landX: min(b.x1 - 12, a.x1 + 40))) }
            if options.isEmpty {
                let x = b.clamp(aim ?? nearX, inset: 15)
                return Hop(takeoffX: a.clamp(x, inset: 6), landing: b, landX: x)
            }
            let target = aim ?? nearX
            return options.min { abs($0.takeoffX - nearX) + abs($0.landX - target) * 0.5 <
                                 abs($1.takeoffX - nearX) + abs($1.landX - target) * 0.5 }!
        }
        if b.x0 >= a.x1 - 30 {
            return Hop(takeoffX: a.x1 - 6, landing: b, landX: b.clamp(b.x0 + 20, inset: 12))
        }
        return Hop(takeoffX: a.x0 + 6, landing: b, landX: b.clamp(b.x1 - 20, inset: 12))
    }
}
