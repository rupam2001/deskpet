import AppKit
import QuartzCore

/// Renders a small image with Core Graphics at the screen's scale.
func renderImage(_ size: CGSize, scale: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
    let w = Int(ceil(size.width * scale)), h = Int(ceil(size.height * scale))
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.scaleBy(x: scale, y: scale)
    let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ns
    draw(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()
}

/// The layer the pet is painted into, fresh each frame.
final class PetLayer: CALayer {
    var painter: PetPainter?
    var pose = PetPose()
    var drawScale: CGFloat = 1
    /// Where the pet's feet are, from the bottom-left of the layer, in unscaled points.
    static let origin = CGPoint(x: 75, y: 44)
    static let size = CGSize(width: 150, height: 132)

    override func draw(in ctx: CGContext) {
        guard let painter else { return }
        ctx.translateBy(x: PetLayer.origin.x * drawScale, y: PetLayer.origin.y * drawScale)
        ctx.scaleBy(x: drawScale, y: drawScale)
        painter.draw(in: ctx, pose: pose)
    }
}

/// A borderless window that catches clicks for one part of the scene. Never takes focus.
final class HitPanel: NSPanel {
    let view = HitView()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        // Fully clear windows let clicks through; a whisper of alpha keeps them.
        backgroundColor = NSColor(calibratedWhite: 1, alpha: 0.008)
        hasShadow = false
        // Turning on floating-panel mode resets the level to "floating", which is below the Dock:
        // set the level afterwards so clicks reach the pet even in front of the Dock.
        isFloatingPanel = true
        level = .statusBar
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = view
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class HitView: NSView {
    var onDown: ((CGPoint) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onUp: ((CGPoint) -> Void)?
    var cursor: NSCursor = .pointingHand

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onDown?(NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { onDrag?(NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { onUp?(NSEvent.mouseLocation) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }
}

/// Everything on screen: the click-through overlay with the pet, house and effects,
/// plus the little click-catching panels over the pet and the house.
final class Stage {
    private(set) var screen: NSScreen
    private let window: NSWindow
    private let root = CALayer()
    private let houseLayer = CALayer()
    private let doorEyes = CALayer()
    private let petLayer = PetLayer()
    private let treatLayer = CALayer()
    private let fxLayer = CALayer()
    private let shadowLayer = CALayer()
    private let catPanel = HitPanel()
    private let housePanel = HitPanel()

    let world: World
    private(set) var pet: Pet!
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var reminderLayer: CALayer?
    private var caption: CALayer?
    private var captionUntil: CFTimeInterval = 0
    private var bubble: CALayer?
    private var bubbleUntil: CFTimeInterval = 0
    private var bubbleDuration: CFTimeInterval = 1.8
    private var bubbleAtDoor = false
    private var houseRect = CGRect.zero
    private var doorCenter = CGPoint.zero
    private var eyesBlinkAt: CFTimeInterval = 0
    private var images: [String: CGImage] = [:]

    // Dragging
    private var downAt: CGPoint?
    private var grabOffset = CGVector.zero
    private var dragging = false
    private var dragVel = CGVector.zero
    private var lastDrag: (CGPoint, CFTimeInterval)?

    private let debugFile = ProcessInfo.processInfo.environment["DESKPET_DEBUG_FILE"]
    private var debugRead: CFTimeInterval = 0

    private var bs: CGFloat { screen.backingScaleFactor }

    init(screen: NSScreen) {
        self.screen = screen
        world = World(screen: screen)
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer = root
        window.contentView = view
        root.frame = view.bounds

        for l in [shadowLayer, houseLayer, doorEyes, treatLayer, petLayer, fxLayer] { root.addSublayer(l) }
        shadowLayer.backgroundColor = rgb(0x000000, 0.18)
        petLayer.anchorPoint = CGPoint(x: PetLayer.origin.x / PetLayer.size.width, y: PetLayer.origin.y / PetLayer.size.height)
        petLayer.needsDisplayOnBoundsChange = true
        // A faint light rim keeps dark cats visible on dark wallpapers.
        petLayer.shadowColor = CGColor(gray: 1, alpha: 1)
        petLayer.shadowOpacity = 0.3
        petLayer.shadowRadius = 1.2
        petLayer.shadowOffset = .zero
        fxLayer.frame = root.bounds
        doorEyes.anchorPoint = CGPoint(x: 0.5, y: 0.5)

        catPanel.view.onDown = { [weak self] p in self?.catDown(p) }
        catPanel.view.onDrag = { [weak self] p in self?.catDrag(p) }
        catPanel.view.onUp = { [weak self] p in self?.catUp(p) }
        catPanel.view.cursor = .openHand
        housePanel.view.onDown = { [weak self] _ in self?.pet.knock() }

        pet = Pet(stage: self, world: world)
        applySettings()
        window.orderFrontRegardless()
        pet.start()
        start()
    }

    func close() {
        timer?.invalidate()
        catPanel.close()
        housePanel.close()
        window.close()
        SoundEngine.shared.setPurring(false)
    }

    func updateScreen(_ s: NSScreen) {
        screen = s
        window.setFrame(s.frame, display: true)
        root.frame = CGRect(origin: .zero, size: s.frame.size)
        fxLayer.frame = root.bounds
        world.updateScreen(s)
        applySettings()
    }

    // MARK: Running

    func setPaused(_ paused: Bool) {
        if paused {
            timer?.invalidate()
            timer = nil
            SoundEngine.shared.setPurring(false)
        } else if timer == nil {
            start()
        }
    }

    private func start() {
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastTick)
        lastTick = now
        world.update(now: now)
        readDebug(now)
        if dragging, let last = lastDrag, now - last.1 > 0.08 { dragVel = .zero }
        VoiceListener.shared.commands.tick(now: now)
        pet.tick(dt: dt)
        render(now)
    }

    // MARK: Settings

    func applySettings() {
        let s = Settings.shared
        let look = makeLook(s.breed, s.furColor)
        let scale = s.size.scale * look.scale
        pet.scale = scale
        petLayer.painter = CatPainter(look: look)
        petLayer.drawScale = scale
        petLayer.contentsScale = bs
        petLayer.bounds = CGRect(x: 0, y: 0, width: PetLayer.size.width * scale, height: PetLayer.size.height * scale)

        // The house, half tucked into a corner.
        let side = s.houseSide
        let f = screen.frame
        if side == .hidden {
            houseLayer.isHidden = true
            doorEyes.isHidden = true
            housePanel.orderOut(nil)
            world.doorX = nil
            if pet.mode == .inHouse { pet.emerge(.calm) }
        } else {
            let hs = s.size.scale
            let size = CGSize(width: 190 * hs, height: 160 * hs)
            let right = side == .right
            let x = right ? f.width - size.width * 0.62 : -size.width * 0.38
            houseRect = CGRect(x: x, y: -4 * hs, width: size.width, height: size.height)
            let doorFrac: CGFloat = right ? 0.3 : 0.7
            doorCenter = CGPoint(x: houseRect.minX + size.width * doorFrac, y: houseRect.minY + size.height * 0.27)
            houseLayer.isHidden = false
            houseLayer.frame = houseRect
            houseLayer.contentsScale = bs
            houseLayer.contents = HousePainter.image(size: size, doorFrac: doorFrac, name: s.name, scale: bs)
            world.doorX = f.minX + doorCenter.x
            world.houseOnRight = right
            // The house panel covers only what's on screen.
            let visible = houseRect.intersection(CGRect(origin: .zero, size: f.size))
            housePanel.setFrame(visible.offsetBy(dx: f.minX, dy: f.minY), display: false)
            housePanel.orderFrontRegardless()
            doorEyes.isHidden = true
        }
        if !s.petting { catPanel.orderOut(nil) }
    }

    // MARK: Drawing

    private func render(_ now: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let f = screen.frame
        let local = CGPoint(x: pet.pos.x - f.minX, y: pet.pos.y - f.minY)
        let s = pet.scale

        // Going in or out of the door: shrink and fade into the dark.
        let d = pet.doorProgress
        petLayer.isHidden = pet.isHidden
        petLayer.opacity = Float(1 - d * d)
        var at = local
        if d > 0 { at.y += d * 14 * s }
        petLayer.position = at
        let k = 1 - d * 0.35
        petLayer.setAffineTransform(CGAffineTransform(scaleX: pet.facing * k, y: k))
        petLayer.pose = pet.pose
        petLayer.setNeedsDisplay()

        // A soft contact shadow when standing.
        if pet.mode == .grounded && pet.pose.loaf < 0.5 {
            shadowLayer.isHidden = false
            shadowLayer.frame = CGRect(x: local.x - 26 * s, y: local.y - 2.5, width: 52 * s, height: 5)
            shadowLayer.cornerRadius = 2.5
        } else {
            shadowLayer.isHidden = true
        }

        // Glowing eyes in the doorway while awake inside.
        let showEyes = pet.mode == .inHouse && !pet.asleepInHouse && !houseLayer.isHidden
        doorEyes.isHidden = !showEyes
        if showEyes {
            if doorEyes.contents == nil || doorEyes.name != "\(Settings.shared.breed.rawValue)" {
                let look = makeLook(Settings.shared.breed, Settings.shared.furColor)
                doorEyes.contents = renderImage(CGSize(width: 30, height: 12), scale: bs) { c in
                    c.setFillColor(look.eye)
                    c.fillEllipse(in: CGRect(x: 2, y: 1, width: 9, height: 10))
                    c.fillEllipse(in: CGRect(x: 19, y: 1, width: 9, height: 10))
                    c.setFillColor(rgb(0x111111))
                    c.fillEllipse(in: CGRect(x: 5.5, y: 1.5, width: 2.5, height: 9))
                    c.fillEllipse(in: CGRect(x: 22.5, y: 1.5, width: 2.5, height: 9))
                }
                doorEyes.name = "\(Settings.shared.breed.rawValue)"
            }
            let hs = Settings.shared.size.scale
            doorEyes.bounds = CGRect(x: 0, y: 0, width: 30 * hs * 0.8, height: 12 * hs * 0.8)
            let look = CGFloat(sin(now * 0.6)) * 6 * hs
            doorEyes.position = CGPoint(x: doorCenter.x + look, y: doorCenter.y + 4 * hs)
            if now > eyesBlinkAt { eyesBlinkAt = now + Double.random(in: 2...5) }
            doorEyes.opacity = eyesBlinkAt - now > 0.15 ? 1 : 0
        }

        // The treat.
        if let t = pet.treat {
            treatLayer.isHidden = false
            if treatLayer.contents == nil { treatLayer.contents = fishImage() }
            treatLayer.bounds = CGRect(x: 0, y: 0, width: 26, height: 14)
            treatLayer.anchorPoint = CGPoint(x: 0.5, y: 0)
            treatLayer.position = CGPoint(x: t.pos.x - f.minX, y: t.pos.y - f.minY)
        } else {
            treatLayer.isHidden = true
        }

        // The caption of what the pet just heard.
        if let cap = caption {
            if now > captionUntil {
                cap.removeFromSuperlayer()
                caption = nil
            } else {
                let base = (bubble != nil && !bubbleAtDoor) ? headPoint(local) : headPoint(local)
                let lift = (bubble?.bounds.height ?? 0) + 6 + (reminderLayer.map { $0.bounds.height + 6 } ?? 0)
                var at = pet.isHidden ? CGPoint(x: doorCenter.x, y: houseRect.maxY - 6 + lift)
                                      : CGPoint(x: base.x, y: base.y + (bubble != nil ? lift : 2))
                // Keep it fully on screen.
                let half = cap.bounds.width / 2 + 6
                at.x = min(max(at.x, half), root.bounds.width - half)
                cap.position = at
                cap.opacity = Float(min(1, (captionUntil - now) / 0.3))
            }
        }

        // A reminder's bubble stays up (bobbing) until the pet is petted.
        if let r = reminderLayer {
            var at = pet.isHidden && !houseLayer.isHidden ? CGPoint(x: doorCenter.x, y: houseRect.maxY - 6) : headPoint(local)
            let left = at.x - r.anchorPoint.x * r.bounds.width
            let clamped = min(max(left, 4), root.bounds.width - r.bounds.width - 4)
            at.x += clamped - left
            at.y = min(at.y, root.bounds.height - r.bounds.height - 4)
            r.position = at
        }

        // The speech bubble follows the head.
        if let b = bubble {
            if now > bubbleUntil {
                b.removeFromSuperlayer()
                bubble = nil
            } else {
                var at = bubbleAtDoor ? CGPoint(x: doorCenter.x, y: houseRect.maxY - 6) : headPoint(local)
                if let r = reminderLayer { at.y += r.bounds.height + 6 }
                // Keep wide speech bubbles fully on screen.
                let left = at.x - b.anchorPoint.x * b.bounds.width
                let clamped = min(max(left, 4), root.bounds.width - b.bounds.width - 4)
                at.x += clamped - left
                at.y = min(at.y, root.bounds.height - b.bounds.height - 4)
                b.position = at
                let age = 1 - (bubbleUntil - now) / bubbleDuration
                b.opacity = Float(age < 0.85 ? 1 : (1 - age) / 0.15)
            }
        }

        updateCatPanel()
        CATransaction.commit()
    }

    private func headPoint(_ local: CGPoint) -> CGPoint {
        let s = pet.scale
        let loaf = pet.pose.loaf > 0.5
        return CGPoint(x: local.x + pet.facing * (loaf ? 14 : 22) * s, y: local.y + (loaf ? 42 : 66) * s)
    }

    // MARK: Effects

    /// What the pet says for each feeling when speech bubbles are on (and nothing more specific was given).
    private static let lines: [String: [String]] = [
        "❗": ["Oh!", "Whoa!", "Hey!", "Ooh!"],
        "❓": ["Hm?", "Huh?", "What's that?", "Mrrp?"],
        "❤️": ["Purrr…", "Love you!", "Hehe", "Nyaa~"],
        "💢": ["Hmph!", "Grr!", "Hey!", "Not now!"],
        "💤": ["Zzz…", "Five more minutes…", "Mmm…"],
        "😸": ["Fun!", "Hehe!", "Wheee!"],
        "♪": ["La la la~", "Mrrr~", "Meow meow~"],
        "💬": ["Meow!", "Mrow!", "Mew?"],
        "😺": ["Hi!", "Hello!", "Mrrp!"],
        "😼": ["Hmm… no.", "I heard you. Not listening.", "Maybe later."],
        "😿": ["Sorry…", "Aww…", "Meep…"],
        "😻": ["Food?!", "Treat!!", "Yum!"],
        "😾": ["Put me down!", "Rude!", "Hmph!"],
        "🏠": ["Nap time…", "Going home!"],
        "👂": ["Hm?", "Yes?", "Mew?"],
        "…": ["…"],
    ]

    /// Show a feeling. With speech bubbles on, shows words instead (`say` if given, else a line for that feeling).
    func emote(_ text: String, say: String? = nil) {
        if reminderLayer != nil { return }
        if Settings.shared.speech {
            let words = say ?? Self.lines[text]?.randomElement()
            if let words { return showSpeech(words + (say == nil || text == "…" ? "" : " " + text), atDoor: false) }
        }
        showBubble(text, atDoor: false)
    }

    func doorEmote(_ text: String, say: String? = nil) {
        guard !houseLayer.isHidden, reminderLayer == nil else { return }
        if Settings.shared.speech {
            let words = say ?? Self.lines[text]?.randomElement()
            if let words { return showSpeech(words + (say == nil || text == "…" ? "" : " " + text), atDoor: true) }
        }
        showBubble(text, atDoor: true)
    }

    /// Words only: shown when speech bubbles are on, nothing otherwise.
    func speakIfOn(_ text: String) {
        if Settings.shared.speech && reminderLayer == nil { showSpeech(text, atDoor: pet.isHidden && !houseLayer.isHidden) }
    }

    /// The reminder note above the pet: stays until cleared.
    func showReminder(_ text: String) {
        clearReminder()
        let font = NSFont.systemFont(ofSize: 14, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(calibratedRed: 0.25, green: 0.16, blue: 0.02, alpha: 1)]
        let str = NSAttributedString(string: text, attributes: attrs)
        let box = str.boundingRect(with: CGSize(width: 210, height: 400), options: [.usesLineFragmentOrigin])
        let tw = ceil(box.width), th = ceil(box.height)
        let w = max(90, tw + 40), body = th + 28, h = body + 12
        let l = CALayer()
        l.contents = renderImage(CGSize(width: w, height: h), scale: bs) { c in
            let rect = CGRect(x: 1, y: 11, width: w - 2, height: body)
            c.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: rgb(0x000000, 0.35))
            c.setFillColor(rgb(0xFFE27A))
            c.addPath(CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil))
            c.fillPath()
            c.move(to: CGPoint(x: 12, y: 13)); c.addLine(to: CGPoint(x: 9, y: 1)); c.addLine(to: CGPoint(x: 26, y: 12))
            c.closePath(); c.fillPath()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            c.setStrokeColor(rgb(0xD9A81C)); c.setLineWidth(1.5)
            c.addPath(CGPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerWidth: 12, cornerHeight: 12, transform: nil))
            c.strokePath()
            let bell = NSAttributedString(string: "🔔", attributes: [.font: NSFont.systemFont(ofSize: 11)])
            bell.draw(at: CGPoint(x: 9, y: rect.maxY - 18))
            let hint = NSAttributedString(string: "pet me to stop", attributes: [.font: NSFont.systemFont(ofSize: 9, weight: .semibold),
                                                                                .foregroundColor: NSColor(calibratedRed: 0.5, green: 0.35, blue: 0.05, alpha: 1)])
            hint.draw(at: CGPoint(x: 26, y: rect.maxY - 15))
            str.draw(with: CGRect(x: 20, y: rect.minY + 7, width: tw + 1, height: th), options: [.usesLineFragmentOrigin])
        }
        l.contentsScale = bs
        l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        l.anchorPoint = CGPoint(x: 11 / w, y: 0)
        fxLayer.addSublayer(l)
        reminderLayer = l
        // The ordinary bubble would sit on top of it.
        bubble?.removeFromSuperlayer()
        bubble = nil
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.3
        pop.toValue = 1
        pop.duration = 0.2
        l.add(pop, forKey: "pop")
        let bob = CABasicAnimation(keyPath: "transform.translation.y")
        bob.fromValue = 0
        bob.toValue = 6
        bob.duration = 0.4
        bob.autoreverses = true
        bob.repeatCount = .infinity
        bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        l.add(bob, forKey: "bob")
    }

    func clearReminder() {
        reminderLayer?.removeFromSuperlayer()
        reminderLayer = nil
    }

    /// The pet says something, whatever the speech-bubble setting (used by "Make … Say").
    func say(_ text: String) {
        showSpeech(text, atDoor: pet.isHidden && !houseLayer.isHidden)
    }

    private func showSpeech(_ text: String, atDoor: Bool) {
        bubble?.removeFromSuperlayer()
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(calibratedWhite: 0.15, alpha: 1)]
        let str = NSAttributedString(string: text, attributes: attrs)
        let box = str.boundingRect(with: CGSize(width: 190, height: 400), options: [.usesLineFragmentOrigin])
        let tw = ceil(box.width), th = ceil(box.height)
        let w = max(40, tw + 22), body = th + 14, h = body + 11
        let l = CALayer()
        l.contents = renderImage(CGSize(width: w, height: h), scale: bs) { c in
            let rect = CGRect(x: 1, y: 10, width: w - 2, height: body)
            c.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: rgb(0x000000, 0.28))
            c.setFillColor(rgb(0xFFFFFF))
            c.addPath(CGPath(roundedRect: rect, cornerWidth: min(14, body / 2), cornerHeight: min(14, body / 2), transform: nil))
            c.fillPath()
            c.move(to: CGPoint(x: 10, y: 12)); c.addLine(to: CGPoint(x: 8, y: 1)); c.addLine(to: CGPoint(x: 21, y: 11))
            c.closePath(); c.fillPath()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            str.draw(with: CGRect(x: 11, y: rect.minY + 7, width: tw + 1, height: th), options: [.usesLineFragmentOrigin])
        }
        l.contentsScale = bs
        l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        l.anchorPoint = CGPoint(x: 9 / w, y: 0)
        fxLayer.addSublayer(l)
        bubble = l
        bubbleAtDoor = atDoor
        bubbleDuration = 1.8 + Double(text.count) * 0.045
        bubbleUntil = CACurrentMediaTime() + bubbleDuration
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.3
        pop.toValue = 1
        pop.duration = 0.18
        l.add(pop, forKey: "pop")
    }

    private func showBubble(_ text: String, atDoor: Bool) {
        bubble?.removeFromSuperlayer()
        let l = CALayer()
        l.contents = bubbleImage(text)
        l.contentsScale = bs
        l.bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
        l.anchorPoint = CGPoint(x: 0.3, y: 0)
        fxLayer.addSublayer(l)
        bubble = l
        bubbleAtDoor = atDoor
        bubbleDuration = 1.8
        bubbleUntil = CACurrentMediaTime() + 1.8
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.3
        pop.toValue = 1
        pop.duration = 0.18
        l.add(pop, forKey: "pop")
    }

    /// A small "heard: …" label, so you can see the cat understood.
    func showCaption(_ text: String) {
        caption?.removeFromSuperlayer()
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let label = "“\(text)” ✓"
        let w = ceil(NSAttributedString(string: label, attributes: [.font: font]).size().width) + 18
        let h: CGFloat = 20
        let l = CALayer()
        l.contents = renderImage(CGSize(width: w, height: h), scale: bs) { c in
            c.setFillColor(rgb(0x2B2B31, 0.92))
            c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
            c.fillPath()
            let str = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: NSColor.white])
            let sz = str.size()
            str.draw(at: CGPoint(x: (w - sz.width) / 2, y: (h - sz.height) / 2))
        }
        l.contentsScale = bs
        l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        l.anchorPoint = CGPoint(x: 0.5, y: 0)
        fxLayer.addSublayer(l)
        caption = l
        captionUntil = CACurrentMediaTime() + 2.2
    }

    func hearts() {
        let local = CGPoint(x: pet.pos.x - screen.frame.minX, y: pet.pos.y - screen.frame.minY)
        let head = headPoint(local)
        for i in 0..<3 {
            let p = CGPoint(x: head.x + CGFloat.random(in: -14...14), y: head.y - 10)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.25) {
                self.floatUpLocal("❤️", at: p, emoji: true)
            }
        }
    }

    /// A "z" or emoji drifting up and fading. `p` is in global coordinates.
    func floatUp(_ text: String, at p: CGPoint, emoji: Bool) {
        floatUpLocal(text, at: CGPoint(x: p.x - screen.frame.minX, y: p.y - screen.frame.minY), emoji: emoji)
    }

    private func floatUpLocal(_ text: String, at p: CGPoint, emoji: Bool) {
        let l = CALayer()
        l.contents = emoji ? emojiImage(text, size: 16) : zImage()
        l.contentsScale = bs
        l.bounds = CGRect(x: 0, y: 0, width: emoji ? 18 : 16, height: emoji ? 18 : 16)
        l.position = p
        l.opacity = 0
        fxLayer.addSublayer(l)
        let drift = CGFloat.random(in: -14...18)
        CATransaction.begin()
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: p)
        move.toValue = NSValue(point: CGPoint(x: p.x + drift, y: p.y + 42))
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.15, 0.6, 1]
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.6
        grow.toValue = 1.25
        let group = CAAnimationGroup()
        group.animations = [move, fade, grow]
        group.duration = 1.8
        l.add(group, forKey: "float")
        CATransaction.commit()
    }

    /// A point just above the house door, in global coordinates.
    func doorPoint(dy: CGFloat) -> CGPoint {
        CGPoint(x: screen.frame.minX + doorCenter.x + 6, y: screen.frame.minY + doorCenter.y + dy)
    }

    func shakeHouse() {
        let a = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        a.values = [0, 0.025, -0.02, 0.015, -0.008, 0]
        a.duration = 0.4
        houseLayer.add(a, forKey: "shake")
        let b = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        b.values = [0, 0.025, -0.02, 0.015, -0.008, 0]
        b.duration = 0.4
        b.beginTime = CACurrentMediaTime() + 0.2
        houseLayer.add(b, forKey: "shake2")
    }

    func treatEaten() {
        treatLayer.isHidden = true
    }

    func sound(_ e: SoundEngine.Effect, gain: Float = 1) {
        let breedPitch: Float = Float(1.15 - (pet.scale - 0.8) * 0.4)
        SoundEngine.shared.play(e, pitch: e == .knock || e == .thud || e == .crunch ? 1 : breedPitch, gain: gain)
    }

    // MARK: Pointer on the pet

    private func updateCatPanel() {
        guard Settings.shared.petting, !pet.isHidden, pet.mode != .entering, pet.mode != .emerging else {
            if catPanel.isVisible && !dragging { catPanel.orderOut(nil) }
            return
        }
        let s = pet.scale
        let loaf = pet.pose.loaf > 0.5
        let w = (loaf ? 70 : 84) * s, h = (loaf ? 44 : 62) * s
        let carried = pet.mode == .carried
        var r = CGRect(x: pet.pos.x - w / 2 + pet.facing * 4 * s, y: pet.pos.y - (carried ? 20 * s : 0), width: w, height: h)
        // A hopping cat that's trying to get your attention is hard to hit: be generous.
        if pet.activeReminder != nil { r = r.insetBy(dx: -18, dy: -12).offsetBy(dx: 0, dy: 6) }
        if catPanel.frame.integral != r.integral {
            catPanel.setFrame(r, display: false)
        }
        if !catPanel.isVisible { catPanel.orderFrontRegardless() }
    }

    private func catDown(_ p: CGPoint) {
        downAt = p
        dragging = false
        grabOffset = CGVector(dx: p.x - pet.pos.x, dy: p.y - pet.pos.y)
        lastDrag = (p, CACurrentMediaTime())
        dragVel = .zero
    }

    private func catDrag(_ p: CGPoint) {
        guard let start = downAt else { return }
        if !dragging && hypot(p.x - start.x, p.y - start.y) > 5 {
            dragging = true
            pet.startCarry()
            NSCursor.closedHand.set()
            // Hold it by the scruff, just under the cursor.
            grabOffset = CGVector(dx: 0, dy: 48 * pet.scale)
        }
        guard dragging else { return }
        let now = CACurrentMediaTime()
        if let (lp, lt) = lastDrag, now > lt {
            let v = CGVector(dx: (p.x - lp.x) / CGFloat(now - lt), dy: (p.y - lp.y) / CGFloat(now - lt))
            dragVel = CGVector(dx: dragVel.dx * 0.5 + v.dx * 0.5, dy: dragVel.dy * 0.5 + v.dy * 0.5)
        }
        lastDrag = (p, now)
        pet.moveCarried(to: CGPoint(x: p.x - grabOffset.dx, y: p.y - grabOffset.dy))
    }

    private func catUp(_ p: CGPoint) {
        if dragging {
            pet.endCarry(velocity: dragVel)
        } else if downAt != nil {
            pet.petted()
        }
        dragging = false
        downAt = nil
        NSCursor.openHand.set()
    }

    // MARK: Images

    private func bubbleImage(_ text: String) -> CGImage? {
        if let i = images["b" + text] { return i }
        let img = renderImage(CGSize(width: 40, height: 40), scale: bs) { c in
            let body = CGRect(x: 2, y: 9, width: 36, height: 29)
            c.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: rgb(0x000000, 0.25))
            c.setFillColor(rgb(0xFFFFFF))
            c.addPath(CGPath(roundedRect: body, cornerWidth: 12, cornerHeight: 12, transform: nil))
            c.fillPath()
            c.move(to: CGPoint(x: 9, y: 12)); c.addLine(to: CGPoint(x: 7, y: 2)); c.addLine(to: CGPoint(x: 17, y: 11))
            c.closePath(); c.fillPath()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            let isEmoji = text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value > 0x2000 } && text != "♪"
            let font = NSFont.systemFont(ofSize: isEmoji ? 18 : 20, weight: .bold)
            let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(calibratedWhite: 0.2, alpha: 1)])
            let sz = str.size()
            str.draw(at: CGPoint(x: body.midX - sz.width / 2, y: body.midY - sz.height / 2))
        }
        images["b" + text] = img
        return img
    }

    private func emojiImage(_ text: String, size: CGFloat) -> CGImage? {
        if let i = images["e" + text] { return i }
        let img = renderImage(CGSize(width: size + 2, height: size + 2), scale: bs) { _ in
            let str = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size * 0.85)])
            let sz = str.size()
            str.draw(at: CGPoint(x: (size + 2 - sz.width) / 2, y: (size + 2 - sz.height) / 2))
        }
        images["e" + text] = img
        return img
    }

    private func zImage() -> CGImage? {
        if let i = images["z"] { return i }
        let img = renderImage(CGSize(width: 16, height: 16), scale: bs) { c in
            let font = NSFont.systemFont(ofSize: 14, weight: .heavy)
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.5)
            shadow.shadowBlurRadius = 2
            let str = NSAttributedString(string: "z", attributes: [.font: font, .foregroundColor: NSColor(calibratedRed: 0.75, green: 0.85, blue: 1, alpha: 1), .shadow: shadow])
            str.draw(at: CGPoint(x: 3, y: -1))
        }
        images["z"] = img
        return img
    }

    private func fishImage() -> CGImage? {
        renderImage(CGSize(width: 26, height: 14), scale: bs) { c in
            c.setFillColor(rgb(0xE9A35B))
            c.fillEllipse(in: CGRect(x: 2, y: 1.5, width: 18, height: 11))
            c.move(to: CGPoint(x: 17, y: 7)); c.addLine(to: CGPoint(x: 25, y: 12)); c.addLine(to: CGPoint(x: 25, y: 2)); c.closePath()
            c.fillPath()
            c.setFillColor(rgb(0x6B3A1E))
            c.fillEllipse(in: CGRect(x: 5, y: 7, width: 2.6, height: 2.6))
            c.setStrokeColor(rgb(0xB86F33)); c.setLineWidth(1)
            for x in [10, 13] as [CGFloat] { c.move(to: CGPoint(x: x, y: 4)); c.addLine(to: CGPoint(x: x, y: 10)); c.strokePath() }
        }
    }

    // MARK: Testing hook

    /// With DESKPET_DEBUG_FILE set, commands written to that file are run once:
    /// knock, treat X Y, call, home, emerge, sleep, explore, pet, hiss, carry X Y, drop.
    private func readDebug(_ now: CFTimeInterval) {
        guard let path = debugFile, now - debugRead > 0.2 else { return }
        debugRead = now
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let cmd = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        try? "".write(toFile: path, atomically: true, encoding: .utf8)
        let parts = cmd.split(separator: " ").map(String.init)
        func num(_ i: Int) -> CGFloat { parts.count > i ? CGFloat(Double(parts[i]) ?? 0) : 0 }
        switch parts[0] {
        case "knock": pet.knock()
        case "treat": pet.dropTreat(at: CGPoint(x: num(1), y: num(2)))
        case "call": pet.call()
        case "home": pet.goHome(rest: true)
        case "emerge": pet.emerge(.happy)
        case "pet": pet.petted()
        case "carry": pet.startCarry(); pet.moveCarried(to: CGPoint(x: num(1), y: num(2)))
        case "drop": pet.endCarry(velocity: .zero)
        case "place": pet.drop(at: CGPoint(x: num(1), y: num(2)))
        case "say": say(parts.dropFirst().joined(separator: " "))
        case "speech": Settings.shared.speech = parts.count > 1 && parts[1] == "on"
        case "remind":
            pet.addReminder(parts.dropFirst(2).joined(separator: " "), due: Date().addingTimeInterval(Double(num(1))))
        case "delremind": if let first = Reminders.shared.items.first { Reminders.shared.remove(first.id) }
        case "parse":
            let r = ReminderParser.parse(VoiceCommands.words(parts.dropFirst().joined(separator: " ")))
            let out = r.map { "\($0.text) @ \(Reminders.clock($0.due)) (\(Reminders.when($0.due)))" } ?? "nil"
            try? out.write(toFile: path + ".out", atomically: true, encoding: .utf8)
        case "hear": VoiceListener.shared.commands.hear(VoiceCommands.words(parts.dropFirst().joined(separator: " ")))
        case "cursor": Pet.debugCursor = parts.count > 2 ? CGPoint(x: num(1), y: num(2)) : nil
        case "state":
            let t = pet.treat.map { "treat=\($0.pos) on=\(String(describing: $0.platformID)) noticed=\($0.noticed)" } ?? "no treat"
            let rem = "reminders: " + Reminders.shared.items.map { "\($0.text)@\(Int($0.due.timeIntervalSinceNow))s" }.joined(separator: ", ") + " active=\(pet.activeReminder?.text ?? "none")\n"
            let voice = rem + "voice: \(VoiceListener.shared.commands.log.joined(separator: ","))\n"
            let frs = voice + world.frames.map { "#\($0.key) \($0.value)" }.joined(separator: "; ")
            let plats = "frames: \(frs)\n" + world.platforms.map { "#\($0.id) y=\(Int($0.y)) \(Int($0.x0))…\(Int($0.x1))" }.joined(separator: "; ")
            let text = "mode=\(pet.mode) act=\(pet.act) pos=\(pet.pos) facing=\(pet.facing) energy=\(pet.energy) annoy=\(pet.annoyance)\n\(t)\ndoor=\(String(describing: world.doorX)) screen=\(world.screen)\n\(plats)\n"
            try? text.write(toFile: path + ".out", atomically: true, encoding: .utf8)
        default: pet.debug(parts[0])
        }
    }
}

extension Pet {
    /// For the testing hook: force an activity by name.
    func debug(_ name: String) {
        guard mode == .grounded else { return }
        switch name {
        case "sleep", "groom", "stretch", "yawn", "hiss", "sit", "watch", "meow", "swat":
            forceAct(name)
        case "explore":
            decide()
        default: break
        }
    }
}
