import SwiftUI

/// Plaza's one volume, for every source. Always in the top right corner: in the top bar, and over a playing video.
struct VolumeFader: View {
    @Environment(AppModel.self) private var app
    var width: CGFloat = 84

    private var symbol: String {
        if app.muted || app.volume == 0 { return "speaker.slash.fill" }
        return app.volume < 0.34 ? "speaker.wave.1.fill" : app.volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { app.muted.toggle() } label: {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 22, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(app.muted ? Theme.muted : Theme.text)
            .help(app.muted ? "Sound on" : "Mute")
            .accessibilityLabel(app.muted ? "Sound on" : "Mute")
            GeometryReader { g in
                let w = g.size.width, at = app.muted ? 0 : app.volume
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line).frame(height: 4)
                    Capsule().fill(Theme.accent).frame(width: w * at, height: 4)
                    Circle().fill(Theme.text).frame(width: 12, height: 12).offset(x: (w - 12) * at)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { app.setVolume((($0.location.x - 6) / (w - 12))) })
            }
            .frame(width: width, height: 30)
            .accessibilityElement()
            .accessibilityLabel("Volume")
            .accessibilityValue("\(Int((app.muted ? 0 : app.volume) * 100)) percent")
            .accessibilityAdjustableAction { app.setVolume(app.volume + ($0 == .increment ? 0.05 : -0.05)) }
            .help("Volume \(Int(app.volume * 100))%")
        }
        .padding(.horizontal, 10).frame(height: 36)
        .overlay(Capsule().strokeBorder(Theme.line))
    }
}

/// The fader over a playing video, on a dark plate so it stays readable.
struct PlayerVolume: View {
    var body: some View { VolumeFader(width: 110).background(Theme.bg.opacity(0.85), in: Capsule()) }
}
