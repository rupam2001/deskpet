import AppKit

/// Development aid: DESKPET_GALLERY=/path/out.png renders every breed in a row of poses and exits.
enum Gallery {
    /// The app icon: a cat sitting in front of its house.
    static func icon(_ s: CGFloat) -> CGImage? {
        renderImage(CGSize(width: s, height: s), scale: 1) { c in
            let inset = s * 0.098
            let rect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
            let path = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.225, cornerHeight: rect.width * 0.225, transform: nil)
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: rgb(0x000000, 0.35))
            c.addPath(path); c.setFillColor(rgb(0xF6C988)); c.fillPath()
            c.restoreGState()
            c.saveGState()
            c.addPath(path); c.clip()
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0xFFE3B8), rgb(0xF3A766)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
            // The house behind, on the right.
            let hw = rect.width * 0.62
            if let house = HousePainter.image(size: CGSize(width: 190, height: 160), doorFrac: 0.3, name: "", scale: max(1, hw / 190 * 1.5)) {
                c.draw(house, in: CGRect(x: rect.maxX - hw * 0.78, y: rect.minY + rect.height * 0.16, width: hw, height: hw * 160 / 190))
            }
            // Floor.
            c.setFillColor(rgb(0xB9773F, 0.55))
            c.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.17))
            // The cat, sitting, happy.
            var pose = PetPose()
            pose.sit = 1; pose.eyes = .happy; pose.tailUp = 0.85; pose.lookY = 0.3
            c.translateBy(x: rect.minX + rect.width * 0.3, y: rect.minY + rect.height * 0.15)
            let k = rect.width / 150
            c.scaleBy(x: k, y: k)
            CatPainter(look: Breed.orangeTabby.look).draw(in: c, pose: pose)
            c.restoreGState()
        }
    }

    static func renderIfAsked() {
        if let dir = ProcessInfo.processInfo.environment["DESKPET_ICONSET"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                               ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
                if let img = icon(CGFloat(px)), let data = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) {
                    try? data.write(to: URL(fileURLWithPath: "\(dir)/icon_\(name).png"))
                }
            }
            exit(0)
        }
        guard let path = ProcessInfo.processInfo.environment["DESKPET_GALLERY"] else { return }
        var poses: [(String, PetPose)] = []
        func add(_ n: String, _ f: (inout PetPose) -> Void) { var p = PetPose(); f(&p); poses.append((n, p)) }
        add("stand") { _ in }
        add("walk") { $0.gait = 1; $0.phase = 0.25; $0.tailUp = 0.8 }
        add("run") { $0.gait = 2; $0.phase = 0.6; $0.tailUp = 0.35 }
        add("sit") { $0.sit = 1; $0.tailUp = 0.15 }
        add("sleep") { $0.loaf = 1; $0.eyes = .closed }
        add("groom") { $0.sit = 1; $0.groom = 1; $0.eyes = .closed; $0.tongue = true }
        add("stretch") { $0.stretch = 1; $0.eyes = .closed; $0.tailUp = 0.95 }
        add("hiss") { $0.arch = 1; $0.earsBack = 1; $0.mouth = 1; $0.eyes = .narrow; $0.tailUp = 0.95 }
        add("jump") { $0.air = 1; $0.tilt = 0.35; $0.tailUp = 0.35 }
        add("carried") { $0.dangle = 1; $0.tailUp = 0.1; $0.eyes = .wide }
        add("petted") { $0.sit = 1; $0.eyes = .happy; $0.tailUp = 0.85 }
        add("eat") { $0.eat = 1; $0.sit = 0.3; $0.eyes = .closed; $0.mouth = 0.3 }
        add("crouch") { $0.crouch = 1; $0.tailUp = 0.3 }
        for (i, ph) in [0.0, 0.25, 0.5, 0.75].enumerated() {
            add("climb \(i + 1)") { $0.climb = 1; $0.tilt = .pi / 2; $0.phase = CGFloat(ph); $0.tailUp = 0.2; $0.earsBack = 0.25; $0.lookY = 0.1 }
        }
        add("swat") { $0.swat = 1; $0.earsBack = 0.9; $0.eyes = .narrow; $0.mouth = 0.6 }

        let cw: CGFloat = 130, ch: CGFloat = 105
        let breeds = Breed.allCases
        let size = CGSize(width: cw * CGFloat(poses.count) + 110, height: ch * CGFloat(breeds.count) + 20)
        let img = renderImage(size, scale: 1.5) { c in
            c.setFillColor(rgb(0xE9EEF3)); c.fill(CGRect(origin: .zero, size: size))
            for (row, breed) in breeds.enumerated() {
                let y = size.height - 10 - ch * CGFloat(row + 1)
                NSAttributedString(string: breed.title, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold)])
                    .draw(at: CGPoint(x: 6, y: y + 40))
                let painter = CatPainter(look: makeLook(breed, .breedDefault))
                for (col, (_, pose)) in poses.enumerated() {
                    c.saveGState()
                    c.translateBy(x: 110 + cw * CGFloat(col) + cw / 2, y: y + 22)
                    c.setFillColor(rgb(0x000000, 0.12)); c.fill(CGRect(x: -50, y: -1, width: 100, height: 1))
                    painter.draw(in: c, pose: pose)
                    c.restoreGState()
                }
            }
            for (col, (name, _)) in poses.enumerated() {
                NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 10)])
                    .draw(at: CGPoint(x: 110 + cw * CGFloat(col) + 40, y: 3))
            }
        }
        if let img, let data = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
        if let house = HousePainter.image(size: CGSize(width: 190, height: 160), doorFrac: 0.3, name: "Mochi", scale: 2),
           let data = NSBitmapImageRep(cgImage: house).representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-house.png")))
        }
        exit(0)
    }
}
