import SwiftUI
import AppKit
import CoreText
import PlazaCore

/// The approved v1 look (docs/DESIGN.md): Vinyl warm palette, Y2K-chrome type logic, rounded everywhere.
enum Theme {
    static func color(_ hex: Int) -> Color {
        let (r, g, b) = Tokens.rgb(hex)
        return Color(red: r, green: g, blue: b)
    }
    static let bg = color(Tokens.background)
    static let deep = color(Tokens.deepSurface)
    static let card = color(Tokens.card)
    static let line = color(Tokens.hairline)
    static let text = color(Tokens.text)
    static let muted = color(Tokens.muted)
    static let accent = color(Tokens.accent)
    static let onAccent = color(Tokens.onAccent)
    static let quebecBlue = color(Tokens.quebecBlue)
    static let radius = CGFloat(Tokens.cardRadius)

    /// Registers bundled fonts (Support/Fonts/*.ttf → Contents/Resources/Fonts) once at launch.
    static func registerFonts() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension.lowercased() == "ttf" || f.pathExtension.lowercased() == "otf" {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
        }
    }

    static var hasMichroma: Bool { NSFont(name: Tokens.displayFont, size: 12) != nil }
    static var hasNunito: Bool { NSFont(name: Tokens.bodyFont, size: 12) != nil }

    /// Display face: Michroma when bundled, otherwise a wide rounded system face as a stand-in.
    static func display(_ size: CGFloat) -> Font {
        hasMichroma ? .custom(Tokens.displayFont, size: size) : .system(size: size, weight: .semibold, design: .rounded).width(.expanded)
    }
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        hasNunito ? .custom(Tokens.bodyFont, size: size).weight(weight) : .system(size: size, weight: weight, design: .rounded)
    }
}

/// Row titles: plain Michroma caps with wide tracking (no coloured pills).
struct RowTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Theme.display(13))
            .tracking(1.8)
            .foregroundStyle(Theme.text)
    }
}

/// Apple draws the music emoji in dark grey, which disappears on Plaza's background: `light` turns it pale.
struct EmojiIcon: View {
    let emoji: String
    var size: CGFloat = 15
    var light = true
    var body: some View {
        if light { Text(emoji).font(.system(size: size)).colorInvert() } else { Text(emoji).font(.system(size: size)) }
    }
}

/// The Québec flag, drawn (Apple has no Québec flag emoji).
struct QuebecFlag: View {
    var on: Bool
    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            ctx.fill(Path(roundedRect: r, cornerRadius: size.height * 0.22), with: .color(Theme.quebecBlue))
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(x: w * 0.42, y: 0, width: w * 0.16, height: h)), with: .color(.white))
            ctx.fill(Path(CGRect(x: 0, y: h * 0.39, width: w, height: h * 0.22)), with: .color(.white))
            for (x, y) in [(0.21, 0.2), (0.79, 0.2), (0.21, 0.8), (0.79, 0.8)] {
                let d = h * 0.17
                ctx.fill(Path(ellipseIn: CGRect(x: w * x - d / 2, y: h * y - d / 2, width: d, height: d)), with: .color(.white))
            }
        }
        .frame(width: 26, height: 18)
        .opacity(on ? 1 : 0.4)
        .saturation(on ? 1 : 0.2)
    }
}

extension TimeInterval {
    var clock: String {
        let s = Int(self)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
