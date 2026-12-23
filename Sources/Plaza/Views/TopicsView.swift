import PlazaCore
import SwiftUI

/// Topics: a button for each subject, and under them the chosen one: what's new, then what Adam saved.
struct TopicsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        let page = model.topicPages[model.topic] ?? .init()
        VStack(spacing: 0) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(Topic.all) { t in
                    TopicButton(topic: t, on: model.topic == t.id, empty: model.topicPages[t.id] == nil) { model.showTopic(t.id) }
                }
            }
            .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 10)
            HStack(spacing: 14) {
                RowTitle(text: Topic.named(model.topic)?.name ?? "")
                Text("\(page.new.count + page.saved.count)").font(Theme.body(13)).foregroundStyle(Theme.muted).monospacedDigit()
                Spacer()
                if model.sorting { ProgressView().controlSize(.small) }
                if let n = model.topicNote {
                    Button(n) { UserDefaults.standard.set("models", forKey: "settingsTab"); openSettings() }
                        .buttonStyle(.plain).font(Theme.body(12)).foregroundStyle(Theme.muted).help("Settings → Models")
                }
                Menu {
                    Section("Not in Topics") {
                        ForEach(model.leftOut, id: \.self) { t in Button(t) { model.openPlaylist(t) } }
                    }
                    Section("Show in Topics") {
                        ForEach(model.topicPlaylists, id: \.self) { t in
                            Toggle(t, isOn: Binding(get: { !model.choices.leftOut.contains(t) }, set: { model.decide(.leftOut, t, $0 ? "0" : "1") }))
                        }
                    }
                } label: { Text("Playlists").font(Theme.body(13, .bold)) }
                    .menuStyle(.button).buttonStyle(.plain).foregroundStyle(Theme.muted).fixedSize()
                    .help("Open the ones left out, or choose which playlists count")
            }
            .padding(.horizontal, 28).padding(.vertical, 8)
            if page.new.isEmpty, page.saved.isEmpty {
                Text(model.sorting ? "Sorting…" : "Nothing here yet").font(Theme.body(14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TileGrid(items: page.new, scale: 1.3, spot: $model.topicSpot, showSource: true, tailTitle: "In your playlists", tail: page.saved)
                    .id(model.topic)
                    .environment(\.playQueue, page.new + page.saved)
            }
        }
        .task { model.sortTopics() }
    }
}

private struct TopicButton: View {
    let topic: Topic
    let on: Bool, empty: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                TopicIcon(id: topic.id).frame(width: 26, height: 26)
                Text(topic.name).font(Theme.body(11, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity).frame(height: 66)
            .foregroundStyle(on ? Theme.onAccent : hover ? Theme.text : Theme.text.opacity(empty ? 0.4 : 0.85))
            .background(on ? Theme.accent : hover ? Theme.card : Theme.deep, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? .clear : Theme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One drawn symbol per topic, all in one style: what the subject is, never a frame from some video.
struct TopicIcon: View {
    let id: String
    private static let symbols: [String: String] = [
        "history": "building.columns", "film": "movieclapper", "smarthome": "homekit", "unifi": "wifi.router",
        "networking": "network", "plexnas": "externaldrive.connected.to.line.below", "apple": "apple.logo", "ai": "sparkles", "food": "fork.knife",
        "comedy": "theatermasks", "news": "newspaper", "politics": "globe.americas", "urbanism": "bicycle", "home": "wrench.and.screwdriver",
        "production": "slider.vertical.3", "musictalk": "music.mic", "design": "lamp.desk", "poetry": "text.quote", "friends": "person.3",
        "miami": "beach.umbrella",
    ]
    var body: some View {
        switch id {
        case "3dprinting": Nozzle().stroke(style: .init(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        case "montreal": MountRoyal().stroke(style: .init(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        case "berlin": TVTower().stroke(style: .init(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        case "losangeles": PalmTree().stroke(style: .init(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        default: Image(systemName: Self.symbols[id] ?? "square.stack").font(.system(size: 20, weight: .medium))
        }
    }
}

private func at(_ r: CGRect, _ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + x / 24 * r.width, y: r.minY + y / 24 * r.height) }

/// A printer's nozzle laying down a line of plastic.
private struct Nozzle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addRoundedRect(in: CGRect(x: at(r, 6, 0).x, y: at(r, 0, 2).y, width: r.width * 12 / 24, height: r.height * 7 / 24), cornerSize: CGSize(width: 2, height: 2))
            p.move(to: at(r, 8, 9)); p.addLine(to: at(r, 10.7, 14.5)); p.addLine(to: at(r, 13.3, 14.5)); p.addLine(to: at(r, 16, 9))
            p.move(to: at(r, 12, 14.5)); p.addLine(to: at(r, 12, 18)); p.addLine(to: at(r, 3, 18))
            p.move(to: at(r, 3, 22)); p.addLine(to: at(r, 21, 22))
        }
    }
}
/// The cross on the mountain.
private struct MountRoyal: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: at(r, 1, 21)); p.addCurve(to: at(r, 12, 12), control1: at(r, 5, 20), control2: at(r, 7, 12))
            p.addCurve(to: at(r, 23, 21), control1: at(r, 17, 12), control2: at(r, 19, 20)); p.closeSubpath()
            p.move(to: at(r, 12, 12)); p.addLine(to: at(r, 12, 2))
            p.move(to: at(r, 8.8, 5.2)); p.addLine(to: at(r, 15.2, 5.2))
        }
    }
}
/// The Fernsehturm: needle, ball, shaft.
private struct TVTower: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: at(r, 12, 1)); p.addLine(to: at(r, 12, 7))
            p.addEllipse(in: CGRect(origin: at(r, 8.5, 7), size: CGSize(width: r.width * 7 / 24, height: r.height * 7 / 24)))
            p.move(to: at(r, 8.7, 10.5)); p.addLine(to: at(r, 15.3, 10.5))
            p.move(to: at(r, 11, 14)); p.addLine(to: at(r, 9.6, 23)); p.move(to: at(r, 13, 14)); p.addLine(to: at(r, 14.4, 23))
            p.move(to: at(r, 6, 23)); p.addLine(to: at(r, 18, 23))
        }
    }
}
private struct PalmTree: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            let top = at(r, 12.5, 8)
            p.move(to: top); p.addQuadCurve(to: at(r, 10, 23), control: at(r, 13, 16))
            for (c, e) in [((6, 2.5), (2, 8.5)), ((8, 7), (4.5, 14)), ((19, 2.5), (22.5, 8.5)), ((17, 7), (20, 14)), ((10.5, 2.5), (8, 1.5)), ((14.5, 2.5), (17.5, 1.5))] as [((Double, Double), (Double, Double))] {
                p.move(to: top); p.addQuadCurve(to: at(r, e.0, e.1), control: at(r, c.0, c.1))
            }
            p.move(to: at(r, 5, 23)); p.addLine(to: at(r, 17, 23))
        }
    }
}

/// Right-click → Topics: where this belongs, for one item or everything by its creator.
struct TopicMenu: View {
    @Environment(AppModel.self) private var model
    let item: Item
    var body: some View {
        Menu("Topics", systemImage: "square.stack") {
            let now = model.topics(of: item)
            ForEach(Topic.all) { t in
                Toggle(t.name, isOn: Binding(get: { now.contains(t.id) }, set: { model.setTopics(item, $0 ? now + [t.id] : now.filter { $0 != t.id }) }))
            }
        }
        if !item.creator.isEmpty {
            Menu("Everything by \(item.creator)", systemImage: "square.stack.3d.up") {
                let now = model.creatorTopics(of: item)
                ForEach(Topic.all) { t in
                    Toggle(t.name, isOn: Binding(get: { now.contains(t.id) }, set: { model.setCreatorTopics(item, $0 ? now + [t.id] : now.filter { $0 != t.id }) }))
                }
                Divider()
                Button("Sort each one by itself") { model.setCreatorTopics(item, nil) }
            }
        }
    }
}
