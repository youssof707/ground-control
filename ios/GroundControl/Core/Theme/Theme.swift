import SwiftUI

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count == 8 {
            self.init(
                .sRGB,
                red: Double((v >> 24) & 0xFF) / 255,
                green: Double((v >> 16) & 0xFF) / 255,
                blue: Double((v >> 8) & 0xFF) / 255,
                opacity: Double(v & 0xFF) / 255
            )
        } else {
            self.init(
                .sRGB,
                red: Double((v >> 16) & 0xFF) / 255,
                green: Double((v >> 8) & 0xFF) / 255,
                blue: Double(v & 0xFF) / 255,
                opacity: 1
            )
        }
    }
}

private func hex(_ value: String) -> SwiftUI.Color { SwiftUI.Color(hex: value) }

enum Theme {
    enum Color {
        static let bg = hex("#0f0d0b")
        static let win = hex("#161311")
        static let surface = hex("#1c1916")
        static let surfaceHi = hex("#23201d")
        static let surfaceLow = hex("#181513")
        static let border = hex("#312d2a")
        static let borderSoft = hex("#25221f")
        static let borderStrong = hex("#3d3935")

        static let text = hex("#edebe7")
        static let textDim = hex("#a8a49f")
        static let textMute = hex("#78746e")
        static let textFaint = hex("#514c47")

        static let accent = hex("#7fb6ee")
        static let accentHi = hex("#8fc2f5")
        static let accentSoft = accent.opacity(0.14)
        static let accentBorder = accent.opacity(0.40)
        static let accentInk = hex("#1a1410")

        static let ok = hex("#6cd092")
        static let okSoft = ok.opacity(0.14)
        static let okBorder = ok.opacity(0.30)

        static let warn = hex("#f2943c")
        static let warnHi = hex("#f7a457")
        static let warnSoft = warn.opacity(0.14)
        static let warnBorder = warn.opacity(0.40)

        static let danger = hex("#fa6863")
        static let dangerHi = hex("#fc7d78")
        static let dangerSoft = danger.opacity(0.14)
        static let dangerBorder = danger.opacity(0.40)

        static let info = hex("#72cede")
        static let infoSoft = info.opacity(0.14)
        static let infoBorder = info.opacity(0.30)

        static let babysit = hex("#d4a0ec")
        static let babysitSoft = babysit.opacity(0.14)
        static let babysitBorder = babysit.opacity(0.40)

        static let neutralSoft = textDim.opacity(0.14)
        static let neutralBorder = textDim.opacity(0.40)

        static let onDanger = SwiftUI.Color.white
        static let scrim = SwiftUI.Color.black.opacity(0.6)
        static let shade = SwiftUI.Color.black
        static let sheen = SwiftUI.Color.white
    }

    enum Font {
        enum Size: CGFloat {
            case xs = 11
            case sm = 12
            case md = 13
            case base = 14
            case lg = 16
            case xl = 18
            case xxl = 22
            case display = 28
        }

        static func make(_ size: Size, _ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            inter(size.rawValue, weight)
        }

        static func of(_ size: CGFloat, _ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            inter(size, weight)
        }

        static func inter(_ size: CGFloat, _ weight: SwiftUI.Font.Weight) -> SwiftUI.Font {
            let name: String
            switch weight {
            case .ultraLight, .thin, .light: name = "Inter-Light"
            case .medium: name = "Inter-Medium"
            case .semibold: name = "Inter-SemiBold"
            case .bold, .heavy, .black: name = "Inter-Bold"
            default: name = "Inter-Regular"
            }
            return SwiftUI.Font.custom(name, fixedSize: size)
        }

        static func mono(_ size: CGFloat = 12, _ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            SwiftUI.Font.system(size: size, weight: weight, design: .monospaced)
        }

        static let xs = make(.xs)
        static let sm = make(.sm)
        static let md = make(.md)
        static let base = make(.base)
        static let lg = make(.lg)
        static let xl = make(.xl)
        static let xxl = make(.xxl)
        static let input = make(.lg)
    }

    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 12
        static let s4: CGFloat = 16
        static let s5: CGFloat = 20
        static let s6: CGFloat = 24
        static let s8: CGFloat = 32
    }

    enum Radius {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 6
        static let button: CGFloat = 8
        static let field: CGFloat = 8
        static let pill: CGFloat = 11
        static let card: CGFloat = 14
        static let modal: CGFloat = 14
        static let sheet: CGFloat = 18
        static let full: CGFloat = 999
    }

    enum Shadow {
        static let sm = GShadow(color: SwiftUI.Color.black.opacity(0.25), radius: 1, y: 1)
        static let md = GShadow(color: SwiftUI.Color.black.opacity(0.35), radius: 8, y: 4)
        static let lg = GShadow(color: SwiftUI.Color.black.opacity(0.5), radius: 24, y: 16)
    }

    enum Motion {
        static let fast = Animation.snappy(duration: 0.22)
        static let overlay = Animation.smooth(duration: 0.3)
        static let spring = Animation.spring(duration: 0.4, bounce: 0.18)
        static let list = Animation.smooth(duration: 0.38)
        static let press = Animation.snappy(duration: 0.1)
        static let pressRelease = Animation.spring(duration: 0.32, bounce: 0.2)

        enum Drawer {
            static let duration: TimeInterval = 0.42
            static let bounce: CGFloat = 0
            static let flingBounce: CGFloat = 0.12
            static let flingVelocity: CGFloat = 1400
            static let reducedDuration: TimeInterval = 0.26
            static let projectionRate: CGFloat = 0.998
            static let maxWidth: CGFloat = 360
            static let widthRatio: CGFloat = 0.84
            static let parallax: CGFloat = 0.26
            static let sidebarDim: CGFloat = 0.5
            static let cardDim: CGFloat = 0.16
            static let cornerRadius: CGFloat = 47
            static let cornerRamp: CGFloat = 0.12
            static let rubberBand: CGFloat = 0.55
            static let shadowOpacity: Float = 0.45
            static let shadowRadius: CGFloat = 22
            static let maxRelativeVelocity: CGFloat = 40
            static let overshootLimit: CGFloat = 0.14
            static let directionBias: CGFloat = 1.2
            static let closingVelocityMargin: CGFloat = 0.8
            static let tapSlop: CGFloat = 10
        }
    }

    enum Layout {
        static let topBarHeight: CGFloat = 52
        static let hairline: CGFloat = 0.5
    }
}

struct GShadow {
    var color: SwiftUI.Color
    var radius: CGFloat
    var y: CGFloat
}

extension View {
    func gShadow(_ shadow: GShadow) -> some View {
        self.shadow(color: shadow.color, radius: shadow.radius, x: 0, y: shadow.y)
    }
}
