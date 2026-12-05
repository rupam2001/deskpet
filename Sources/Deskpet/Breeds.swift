import AppKit

enum CoatPattern { case solid, tabby, tuxedo, calico, points, spots }
enum EarStyle { case normal, folded, big, tufted }

/// Everything the painter needs to know about how a particular cat looks.
struct CatLook {
    var base: CGColor
    var belly: CGColor
    /// Stripes, spots, Siamese points or calico's dark patches.
    var marking: CGColor
    /// Calico's orange patches.
    var patch: CGColor
    var eye: CGColor
    var nose: CGColor
    var pattern: CoatPattern
    var ears: EarStyle
    /// 0 sleek … 1 very fluffy (thicker tail, cheek ruff).
    var fluff: CGFloat
    /// 0 … 1: rounder, chubbier face.
    var round: CGFloat
    /// Body thickness factor.
    var bulk: CGFloat
    /// Breed size factor.
    var scale: CGFloat
    var wrinkles = false
}

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func mixColor(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
    let ca = a.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
    let cb = b.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
    func c(_ i: Int) -> CGFloat { ca[min(i, ca.count - 1)] * (1 - t) + cb[min(i, cb.count - 1)] * t }
    return CGColor(red: c(0), green: c(1), blue: c(2), alpha: c(3))
}

func shade(_ c: CGColor, _ amount: CGFloat) -> CGColor {
    amount >= 0 ? mixColor(c, rgb(0xFFFFFF), amount) : mixColor(c, rgb(0x000000), -amount)
}

enum Breed: Int, CaseIterable {
    case orangeTabby, black, tuxedo, siamese, calico, persian, maineCoon, scottishFold, britishShorthair, bengal, russianBlue, sphynx

    var title: String {
        ["Orange Tabby", "Black Cat", "Tuxedo", "Siamese", "Calico", "Persian", "Maine Coon",
         "Scottish Fold", "British Shorthair", "Bengal", "Russian Blue", "Sphynx"][rawValue]
    }

    var look: CatLook {
        switch self {
        case .orangeTabby:
            return CatLook(base: rgb(0xE8913A), belly: rgb(0xF8D6A8), marking: rgb(0xB4601E), patch: rgb(0xE8913A),
                           eye: rgb(0xBFD63E), nose: rgb(0xE79A9A), pattern: .tabby, ears: .normal, fluff: 0.2, round: 0.2, bulk: 1, scale: 1)
        case .black:
            return CatLook(base: rgb(0x26262C), belly: rgb(0x2E2E35), marking: rgb(0x1B1B20), patch: rgb(0x26262C),
                           eye: rgb(0xF2B53A), nose: rgb(0x3A3236), pattern: .solid, ears: .normal, fluff: 0.1, round: 0.1, bulk: 0.95, scale: 1)
        case .tuxedo:
            return CatLook(base: rgb(0x26262C), belly: rgb(0xF5F3EE), marking: rgb(0xF5F3EE), patch: rgb(0x26262C),
                           eye: rgb(0x8CCB6B), nose: rgb(0xE6A0A6), pattern: .tuxedo, ears: .normal, fluff: 0.2, round: 0.2, bulk: 1, scale: 1)
        case .siamese:
            return CatLook(base: rgb(0xF1E5D0), belly: rgb(0xF8F1E4), marking: rgb(0x4A3327), patch: rgb(0xF1E5D0),
                           eye: rgb(0x5AA8E6), nose: rgb(0x3E2B23), pattern: .points, ears: .big, fluff: 0, round: 0, bulk: 0.9, scale: 1)
        case .calico:
            return CatLook(base: rgb(0xF6F1E8), belly: rgb(0xFBF8F2), marking: rgb(0x2C2C31), patch: rgb(0xE08A3C),
                           eye: rgb(0x9CCB4A), nose: rgb(0xEBA1A4), pattern: .calico, ears: .normal, fluff: 0.2, round: 0.2, bulk: 1, scale: 1)
        case .persian:
            return CatLook(base: rgb(0xF7F3EC), belly: rgb(0xFFFFFF), marking: rgb(0xE6DFD3), patch: rgb(0xF7F3EC),
                           eye: rgb(0x4E9BE0), nose: rgb(0xEBA0A8), pattern: .solid, ears: .normal, fluff: 1, round: 1, bulk: 1.12, scale: 1)
        case .maineCoon:
            return CatLook(base: rgb(0x8B6A4B), belly: rgb(0xDBC4A5), marking: rgb(0x4D3928), patch: rgb(0x8B6A4B),
                           eye: rgb(0xCCA43B), nose: rgb(0xB57B6E), pattern: .tabby, ears: .tufted, fluff: 0.85, round: 0.3, bulk: 1.1, scale: 1.2)
        case .scottishFold:
            return CatLook(base: rgb(0x9CA2AB), belly: rgb(0xCBCFD5), marking: rgb(0x7D838C), patch: rgb(0x9CA2AB),
                           eye: rgb(0xE2A23C), nose: rgb(0x8E7E84), pattern: .solid, ears: .folded, fluff: 0.35, round: 1, bulk: 1.05, scale: 0.95)
        case .britishShorthair:
            return CatLook(base: rgb(0x7F8896), belly: rgb(0x96A0AD), marking: rgb(0x6D7582), patch: rgb(0x7F8896),
                           eye: rgb(0xE9A23A), nose: rgb(0x6E6A75), pattern: .solid, ears: .normal, fluff: 0.3, round: 1, bulk: 1.15, scale: 1.05)
        case .bengal:
            return CatLook(base: rgb(0xD8A65A), belly: rgb(0xF2DBAA), marking: rgb(0x6A4424), patch: rgb(0xD8A65A),
                           eye: rgb(0x9BCB52), nose: rgb(0xC88A78), pattern: .spots, ears: .normal, fluff: 0, round: 0, bulk: 0.95, scale: 1.05)
        case .russianBlue:
            return CatLook(base: rgb(0x8C98A7), belly: rgb(0xA2ADBA), marking: rgb(0x7A8594), patch: rgb(0x8C98A7),
                           eye: rgb(0x6FD38E), nose: rgb(0x6F7280), pattern: .solid, ears: .normal, fluff: 0.05, round: 0, bulk: 0.92, scale: 1)
        case .sphynx:
            var l = CatLook(base: rgb(0xE9C2AE), belly: rgb(0xF1D3C3), marking: rgb(0xD9A893), patch: rgb(0xE9C2AE),
                            eye: rgb(0x93D16A), nose: rgb(0xD98E8E), pattern: .solid, ears: .big, fluff: 0, round: 0, bulk: 0.88, scale: 0.95)
            l.wrinkles = true
            return l
        }
    }
}

enum FurColor: Int, CaseIterable {
    case breedDefault, ginger, black, white, grey, cream, brown, chocolate

    var title: String {
        ["Breed Default", "Ginger", "Black", "White", "Grey", "Cream", "Brown", "Chocolate"][rawValue]
    }

    var color: CGColor? {
        switch self {
        case .breedDefault: return nil
        case .ginger: return rgb(0xE8913A)
        case .black: return rgb(0x26262C)
        case .white: return rgb(0xF5F2EC)
        case .grey: return rgb(0x8E949C)
        case .cream: return rgb(0xEBD3AE)
        case .brown: return rgb(0x8B6A4B)
        case .chocolate: return rgb(0x5B3A2A)
        }
    }
}

/// The breed's look, with the fur colour swapped if the user picked one.
func makeLook(_ breed: Breed, _ fur: FurColor) -> CatLook {
    var l = breed.look
    guard let c = fur.color else { return l }
    switch l.pattern {
    case .points:
        l.marking = shade(c, -0.45)
    case .calico:
        l.patch = c
    case .tuxedo:
        l.base = c
    default:
        l.base = c
        l.belly = shade(c, 0.35)
        l.marking = shade(c, -0.3)
    }
    return l
}
