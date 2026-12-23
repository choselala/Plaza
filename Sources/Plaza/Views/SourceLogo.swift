import SwiftUI
import AppKit
import AdonisKit
import PlazaCore

/// A service's logo at heading size. Drawn where the shape is simple, because site icons are only 32 px and look
/// soft at this size; Podcasts comes from the app on this Mac; the rest from the shared icon cache.
struct SourceLogo: View {
    let source: Source
    var height: CGFloat = 28

    var body: some View {
        Group {
            switch source {
            case .youtube:
                ZStack {
                    RoundedRectangle(cornerRadius: height * 0.24, style: .continuous).fill(Theme.color(0xff0033))
                    PlayTriangle().fill(.white).frame(width: height * 0.36, height: height * 0.42).offset(x: height * 0.03)
                }
                .frame(width: height * 1.42, height: height)
            case .patreon:
                PatreonShape().fill(Theme.text).frame(width: height, height: height)
            case .substack:
                SubstackShape().fill(Theme.color(0xff6719)).frame(width: height * 0.88, height: height)
            case .podcasts:
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/System/Applications/Podcasts.app"))
                    .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: height * 1.2, height: height * 1.2)       // the icon has a clear margin
            case .pbs: ServiceIcon(domain: "pbs.org", symbol: "tv", size: height)
            case .kanopy: Text("kanopy").font(.system(size: height * 0.82, weight: .medium, design: .serif)).foregroundStyle(Theme.text).fixedSize()
            case .vimeo: ServiceIcon(domain: "vimeo.com", symbol: "v.circle", size: height)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(source.displayName)
        .help(source.displayName)
    }
}

private struct PlayTriangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}

/// On a 24 × 24 grid.
private struct PatreonShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        func c(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + x / 24 * r.width, y: r.minY + y / 24 * r.height) }
        p.move(to: c(22.957, 7.21))
        p.addCurve(to: c(17.766, 0.728), control1: c(22.953, 4.146), control2: c(20.566, 1.634))
        p.addCurve(to: c(6.382, 1.332), control1: c(14.288, -0.397), control2: c(9.702, -0.234))
        p.addCurve(to: c(1.046, 11.54), control1: c(2.357, 3.231), control2: c(1.093, 7.391))
        p.addCurve(to: c(6.415, 24), control1: c(1.007, 14.951), control2: c(1.348, 23.936))
        p.addCurve(to: c(12.483, 16.859), control1: c(10.18, 24.047), control2: c(10.741, 19.196))
        p.addCurve(to: c(17.284, 14.241), control1: c(13.723, 15.197), control2: c(15.319, 14.727))
        p.addCurve(to: c(22.957, 7.21), control1: c(20.66, 13.405), control2: c(22.962, 10.74))
        p.closeSubpath()
        return p
    }
}

/// Two bars over an open envelope.
private struct SubstackShape: Shape {
    func path(in r: CGRect) -> Path {
        let h = r.height / 24
        return Path { p in
            p.addRect(CGRect(x: r.minX, y: r.minY, width: r.width, height: 2.84 * h))
            p.addRect(CGRect(x: r.minX, y: r.minY + 5.41 * h, width: r.width, height: 2.84 * h))
            p.move(to: CGPoint(x: r.minX, y: r.minY + 10.81 * h)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 10.81 * h))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX, y: r.minY + 18.11 * h))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}
