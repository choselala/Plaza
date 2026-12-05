import Foundation

/// Approved v1 look (docs/DESIGN.md). Plain values so PlazaCore stays UI-free; the app wraps them in SwiftUI Color.
public enum Tokens {
    public static let background = 0x21160f
    public static let deepSurface = 0x1a110b
    public static let card = 0x33241a
    public static let hairline = 0x3d2b1f
    public static let text = 0xf3e3cc
    public static let muted = 0xb59a7c
    public static let accent = 0xe08a3c
    public static let onAccent = 0x21160f
    public static let quebecBlue = 0x0b3f9e

    public static let cardRadius: Double = 18
    public static let smallRadius: Double = 12
    public static let displayFont = "Michroma"
    public static let bodyFont = "Nunito"
    public static let displayTracking: Double = 0.14     // em
    public static let greyscaleFade: Double = 0.45       // seconds, ease

    /// (r, g, b) in 0...1 for a 0xRRGGBB value.
    public static func rgb(_ hex: Int) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xff) / 255, Double((hex >> 8) & 0xff) / 255, Double(hex & 0xff) / 255)
    }
}
