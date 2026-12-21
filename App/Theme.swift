import SwiftUI
import HokieQueueCore

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

enum Theme {
    /// Bottom scroll margin so the last card clears the floating tab bar.
    static let tabBarClearance: CGFloat = 72

    static let maroon = Color(hex: 0x861F41)
    static let orange = Color(hex: 0xE5751F)
    static let cream = Color(hex: 0xFBF6EE)
    static let cardSecondary = Color(hex: 0x7A6C60)
    static let deepMaroon = Color(hex: 0x3D0D22)

    /// Fraunces (SIL OFL, bundled in App/Fonts) for titles and big numbers; SF for everything else.
    /// Scales with Dynamic Type relative to `style`.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("FrauncesHQ-ExtraBold", size: size, relativeTo: style)
    }
    static func displaySemibold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("FrauncesHQ-SemiBold", size: size, relativeTo: style)
    }

    static let background = LinearGradient(
        colors: [Color(hex: 0x5A1330), Color(hex: 0x3D0D22), Color(hex: 0x2A0A18)],
        startPoint: .top, endPoint: .bottom)

    /// Wait-level colors; nil level (closed / no estimate) uses neutral card text.
    static func colors(for level: WaitLevel?) -> (fg: Color, bg: Color) {
        switch level {
        case .short?: return (Color(hex: 0x3F7A45), Color(hex: 0xE2EFDC))
        case .medium?: return (Color(hex: 0xA86410), Color(hex: 0xFDE9C9))
        case .long?: return (Color(hex: 0xC0391B), Color(hex: 0xFBD9CC))
        case nil: return (cardSecondary, Color(hex: 0xEFE7DC))
        }
    }
}
