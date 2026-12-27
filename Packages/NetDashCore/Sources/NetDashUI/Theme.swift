import SwiftUI
import NetDashCore

public struct Theme: Sendable {
    public let chassis, meshDot, screen, screenEdge, fg, dim, unlit, accent, warn, bad, btnBg, btnEdge, btnFg, pillFg: Color

    private init(_ h: [UInt32]) {
        let c = h.map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
        chassis = c[0]; meshDot = c[1]; screen = c[2]; screenEdge = c[3]; fg = c[4]; dim = c[5]; unlit = c[6]
        accent = c[7]; warn = c[8]; bad = c[9]; btnBg = c[10]; btnEdge = c[11]; btnFg = c[12]; pillFg = c[13]
    }

    /// The theme, with the user's accent in place of its own when one is set.
    public static func named(_ name: ThemeName, accent: String?) -> Theme {
        var h = named(name)
        guard let accent, accent.count == 6, let v = UInt32(accent, radix: 16) else { return Theme(h) }
        h[7] = v
        // Text on the accent-filled status bar goes dark when the accent is light.
        let light = 0.299 * Double(v >> 16 & 255) + 0.587 * Double(v >> 8 & 255) + 0.114 * Double(v & 255) > 150
        h[13] = light ? 0x080808 : 0xf7f7f5
        return Theme(h)
    }

    private static func named(_ name: ThemeName) -> [UInt32] {
        switch name {
        case .vermilion:
            [0x181818, 0x252525, 0x0d0d0d, 0x272727, 0xf4f4f2, 0x70706e, 0x242424, 0xea5127, 0xf09c27, 0xff2e2e, 0x202020, 0x565656, 0xf4f4f2, 0xf7f7f5]
        case .mono:
            [0x141414, 0x222222, 0x080808, 0x2a2a2a, 0xffffff, 0x737373, 0x222222, 0xffffff, 0xd4d4d4, 0xff2e2e, 0x1a1a1a, 0x555555, 0xffffff, 0x080808]
        case .matrix:
            [0x081209, 0x102412, 0x040a05, 0x1b3b1e, 0x00ff41, 0x2e8b3e, 0x0f2613, 0x00ff41, 0xffb000, 0xff4d4d, 0x0b1a0c, 0x2e8b3e, 0x00ff41, 0x040a05]
        }
    }
}
