import AppKit

/// The pet's little wooden house, drawn once into an image.
enum HousePainter {
    static func image(size: CGSize, doorFrac: CGFloat, name: String, scale: CGFloat) -> CGImage? {
        renderImage(size, scale: scale) { c in
            let W = size.width, H = size.height
            let k = W / 190
            let wood = rgb(0xC98A55), woodDark = rgb(0x9E6538), roof = rgb(0xB8473A), roofDark = rgb(0x8E3129)

            // Walls.
            let body = CGRect(x: 10 * k, y: 0, width: W - 20 * k, height: H * 0.62)
            c.setFillColor(wood)
            c.fill(body)
            // Planks.
            c.setStrokeColor(woodDark.copy(alpha: 0.45)!)
            c.setLineWidth(1.2 * k)
            var y = body.minY + 16 * k
            while y < body.maxY - 4 {
                c.move(to: CGPoint(x: body.minX, y: y)); c.addLine(to: CGPoint(x: body.maxX, y: y)); c.strokePath()
                y += 16 * k
            }
            // Corner posts.
            c.setFillColor(woodDark)
            c.fill(CGRect(x: body.minX, y: 0, width: 7 * k, height: body.height))
            c.fill(CGRect(x: body.maxX - 7 * k, y: 0, width: 7 * k, height: body.height))

            // Roof: an overhanging gable with shingles.
            let eave = body.maxY - 6 * k
            let peak = CGPoint(x: W / 2, y: H - 2 * k)
            let roofPath = CGMutablePath()
            roofPath.move(to: CGPoint(x: 0, y: eave))
            roofPath.addLine(to: peak)
            roofPath.addLine(to: CGPoint(x: W, y: eave))
            roofPath.addLine(to: CGPoint(x: W - 8 * k, y: eave - 10 * k))
            roofPath.addLine(to: CGPoint(x: 8 * k, y: eave - 10 * k))
            roofPath.closeSubpath()
            c.setShadow(offset: CGSize(width: 0, height: -3 * k), blur: 4 * k, color: rgb(0x000000, 0.3))
            c.addPath(roofPath)
            c.setFillColor(roof)
            c.fillPath()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            c.saveGState()
            c.addPath(roofPath)
            c.clip()
            c.setStrokeColor(roofDark.copy(alpha: 0.6)!)
            c.setLineWidth(1.5 * k)
            var ry = eave + 4 * k
            var row = 0
            while ry < H {
                c.move(to: CGPoint(x: 0, y: ry)); c.addLine(to: CGPoint(x: W, y: ry)); c.strokePath()
                var sx: CGFloat = row % 2 == 0 ? 0 : 9 * k
                while sx < W {
                    c.move(to: CGPoint(x: sx, y: ry)); c.addLine(to: CGPoint(x: sx, y: ry - 9 * k)); c.strokePath()
                    sx += 18 * k
                }
                ry += 9 * k
                row += 1
            }
            c.restoreGState()
            // Roof trim.
            c.setStrokeColor(rgb(0xF2E3C8))
            c.setLineWidth(3 * k)
            c.move(to: CGPoint(x: 2 * k, y: eave + 1 * k)); c.addLine(to: CGPoint(x: peak.x, y: peak.y - 1 * k))
            c.addLine(to: CGPoint(x: W - 2 * k, y: eave + 1 * k)); c.strokePath()

            // Arched door.
            let dw = 54 * k, dh = 62 * k
            let dx = W * doorFrac - dw / 2
            let door = CGMutablePath()
            door.move(to: CGPoint(x: dx, y: 0))
            door.addLine(to: CGPoint(x: dx, y: dh - dw / 2))
            door.addArc(center: CGPoint(x: dx + dw / 2, y: dh - dw / 2), radius: dw / 2, startAngle: .pi, endAngle: 0, clockwise: true)
            door.addLine(to: CGPoint(x: dx + dw, y: 0))
            door.closeSubpath()
            c.addPath(door)
            c.setStrokeColor(woodDark)
            c.setLineWidth(7 * k)
            c.strokePath()
            c.saveGState()
            c.addPath(door)
            c.clip()
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [rgb(0x0E0907), rgb(0x2A1A12)] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: dh), end: CGPoint(x: 0, y: 0), options: [])
            // A cushion inside.
            c.setFillColor(rgb(0x6E8BC2, 0.55))
            c.fillEllipse(in: CGRect(x: dx + 4 * k, y: -6 * k, width: dw - 8 * k, height: 16 * k))
            c.restoreGState()

            if !name.isEmpty {
                // Name plate above the door.
                let plate = CGRect(x: W * doorFrac - 34 * k, y: dh + 8 * k, width: 68 * k, height: 18 * k)
                c.setShadow(offset: CGSize(width: 0, height: -1), blur: 2 * k, color: rgb(0x000000, 0.3))
                c.addPath(CGPath(roundedRect: plate, cornerWidth: 5 * k, cornerHeight: 5 * k, transform: nil))
                c.setFillColor(rgb(0xF4E6CB))
                c.fillPath()
                c.setShadow(offset: .zero, blur: 0, color: nil)
                var fontSize = 12 * k
                var str: NSAttributedString
                repeat {
                    str = NSAttributedString(string: name, attributes: [
                        .font: NSFont(name: "Chalkboard SE Bold", size: fontSize) ?? NSFont.boldSystemFont(ofSize: fontSize),
                        .foregroundColor: NSColor(calibratedRed: 0.45, green: 0.25, blue: 0.13, alpha: 1)])
                    fontSize -= 0.5
                } while str.size().width > plate.width - 8 * k && fontSize > 6
                let sz = str.size()
                str.draw(at: CGPoint(x: plate.midX - sz.width / 2, y: plate.midY - sz.height / 2))
            }

            // A paw print on the wall beside the door.
            let px = doorFrac < 0.5 ? W * doorFrac + 46 * k : W * doorFrac - 46 * k
            c.setFillColor(woodDark.copy(alpha: 0.7)!)
            c.fillEllipse(in: CGRect(x: px - 6 * k, y: 30 * k, width: 12 * k, height: 10 * k))
            for (ox, oy) in [(-7, 11), (-2.5, 15), (2.5, 15), (7, 11)] as [(CGFloat, CGFloat)] {
                c.fillEllipse(in: CGRect(x: px + ox * k - 2.3 * k, y: 30 * k + oy * k - 2 * k, width: 4.6 * k, height: 5 * k))
            }

            // A food bowl outside the door.
            let bx = doorFrac < 0.5 ? W * doorFrac - dw / 2 - 30 * k : W * doorFrac + dw / 2 + 6 * k
            if bx > 0 && bx < W - 24 * k {
                c.setFillColor(rgb(0x3D78C9))
                let bowl = CGMutablePath()
                bowl.move(to: CGPoint(x: bx, y: 10 * k))
                bowl.addLine(to: CGPoint(x: bx + 24 * k, y: 10 * k))
                bowl.addLine(to: CGPoint(x: bx + 20 * k, y: 0))
                bowl.addLine(to: CGPoint(x: bx + 4 * k, y: 0))
                bowl.closeSubpath()
                c.addPath(bowl)
                c.fillPath()
                c.setFillColor(rgb(0xB7743F))
                c.fillEllipse(in: CGRect(x: bx + 3 * k, y: 7 * k, width: 18 * k, height: 6 * k))
            }
        }
    }
}
