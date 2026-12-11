import SwiftUI

// MARK: - Sprinkles color tokens (spec: "Design tokens")

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum Sprinkles {
    // Surfaces
    static let background = Color(hex: 0xFFF8FA)
    static let card = Color(hex: 0xFFFFFF)
    static let cardShadow = Color(hex: 0xF3C9D8)

    // Text
    static let ink = Color(hex: 0x3A2340)
    static let muted = Color(hex: 0x6E5675)

    // Accent
    static let accent = Color(hex: 0xD6336C)
    static let link = Color(hex: 0xC2255C)

    // Pinks
    static let softPink = Color(hex: 0xFFD6E4)
    static let track = Color(hex: 0xFBE4EC)
    static let fullDay = Color(hex: 0xF7A8C4)

    // Mint (money & success)
    static let mint = Color(hex: 0xCDEFE3)
    static let onMint = Color(hex: 0x1E4D3B)

    // Pills
    static let paidBG = Color(hex: 0xD3F5E6)
    static let paidFG = Color(hex: 0x1E6B4A)
    static let dueBG = Color(hex: 0xFFE8B8)
    static let dueFG = Color(hex: 0x7A4B00)
    /// Delete / remove actions.
    static let danger = Color(hex: 0xC62828)

    // Lines
    static let divider = Color(hex: 0xF6DCE6)
    static let outline = Color(hex: 0xF3C9D8)

    // Shapes
    static let cardRadius: CGFloat = 24
    static let inputRadius: CGFloat = 16
    static let minTouch: CGFloat = 44
    static let primaryButtonHeight: CGFloat = 52
}

// MARK: - Nunito type styles
// Fonts are static instances of Nunito (SIL OFL) bundled in Resources/Fonts.
// `relativeTo:` keeps Dynamic Type scaling.

enum NunitoWeight: String {
    case regular = "Nunito-Regular"
    case semibold = "Nunito-SemiBold"
    case bold = "Nunito-Bold"
    case extraBold = "Nunito-ExtraBold"
    case black = "Nunito-Black"
}

extension Font {
    static func nunito(_ size: CGFloat, _ weight: NunitoWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    /// 30pt / 900 — screen titles
    static let screenTitle = nunito(30, .black, relativeTo: .largeTitle)
    /// 18pt / 900 — section titles
    static let sectionTitle = nunito(18, .black, relativeTo: .title3)
    /// 15pt — body
    static let crumbBody = nunito(15, .regular, relativeTo: .body)
    static let crumbBodyBold = nunito(15, .extraBold, relativeTo: .body)
    /// 13pt — labels / secondary
    static let crumbLabel = nunito(13, .regular, relativeTo: .subheadline)
    static let crumbLabelBold = nunito(13, .extraBold, relativeTo: .subheadline)
    /// 12pt — captions, pills
    static let crumbCaption = nunito(12, .regular, relativeTo: .caption)
    static let crumbPill = nunito(12, .extraBold, relativeTo: .caption)
    /// Big numbers
    static func bigNumber(_ size: CGFloat = 28) -> Font { nunito(size, .black, relativeTo: .title) }
}

// MARK: - Money formatting

enum Money {
    static func format(_ value: Decimal, cents: Bool = false) -> String {
        value.formatted(
            .currency(code: Locale.current.currency?.identifier ?? "USD")
                .precision(.fractionLength(cents ? 2 : 0))
        )
    }
}
