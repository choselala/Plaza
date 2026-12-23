import Foundation

/// What Adam decided about creators and topics, the same on every Mac. Each decision is its own small file in iCloud Drive that is never edited, so
/// two Macs can't get in each other's way; the state is all of them read in order.
public struct CreatorChoices: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case favourite, hidden, added, joined, topic, creatorTopic, leftOut }
    public struct Event: Codable, Equatable, Sendable {
        public var clock: Int64         // milliseconds, always later than any event this Mac had seen
        public var device: String
        public var kind: Kind
        public var creator: String
        /// "1", "0", or for `joined` the creator it belongs to ("" = on its own again). For `topic` (`creator` is a video's
        /// `TopicSort.key`) and `creatorTopic`: topics with commas, "-" for none, "" to let the model decide. `leftOut`: a playlist's title.
        public var value: String
        public init(clock: Int64, device: String, kind: Kind, creator: String, value: String) {
            self.clock = clock; self.device = device; self.kind = kind; self.creator = creator; self.value = value
        }
    }
    public private(set) var favourites: Set<String> = [], hidden: Set<String> = [], added: Set<String> = []
    public private(set) var joined: [String: String] = [:]
    public private(set) var topics: [String: [String]] = [:], creatorTopics: [String: [String]] = [:], leftOut: Set<String> = []
    public private(set) var clock: Int64 = 0

    public init(_ events: [Event] = []) {
        for e in events.sorted(by: { ($0.clock, $0.device) < ($1.clock, $1.device) }) { apply(e) }
    }

    public mutating func apply(_ e: Event) {
        clock = max(clock, e.clock)
        func set(_ s: inout Set<String>) { if e.value == "1" { s.insert(e.creator) } else { s.remove(e.creator) } }
        let list = e.value.isEmpty ? nil : e.value.split(separator: ",").map(String.init).filter { $0 != "-" }
        switch e.kind {
        case .topic: topics[e.creator] = list
        case .creatorTopic: creatorTopics[e.creator] = list
        case .leftOut: set(&leftOut)
        case .favourite: set(&favourites)
        case .hidden: set(&hidden)
        case .added: set(&added)
        case .joined: joined[e.creator] = e.value.isEmpty || e.value == e.creator ? nil : e.value
        }
    }

    /// Follows joins to the last one; two Macs joining A to B and B to A at once can't make it run forever.
    public func home(of key: String) -> String {
        var k = key, seen: Set<String> = [key]
        while let next = joined[k] {
            guard seen.insert(next).inserted else { return seen.min()! }
            k = next
        }
        return k
    }
}

/// The event files: `<root>/user/<this Mac>/events/<clock>.json`.
public struct ChoiceFiles: Sendable {
    public let root: URL, device: String
    public init(root: URL, device: String) { self.root = root; self.device = device }

    public func write(_ kind: CreatorChoices.Kind, _ creator: String, _ value: String, after clock: Int64) throws -> CreatorChoices.Event {
        let e = CreatorChoices.Event(clock: max(clock + 1, Int64(Date().timeIntervalSince1970 * 1000)), device: device, kind: kind, creator: creator, value: value)
        let dir = root.appendingPathComponent("user/\(device)/events", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(e).write(to: dir.appendingPathComponent("\(e.clock).json"), options: .atomic)
        return e
    }

    /// Every Mac's events, and how many files iCloud hasn't brought here yet (it is asked for them).
    public func read() -> (events: [CreatorChoices.Event], waiting: Int) {
        let fm = FileManager.default, keys: [URLResourceKey] = [.ubiquitousItemDownloadingStatusKey]
        var events: [CreatorChoices.Event] = [], waiting = 0
        for f in (fm.enumerator(at: root.appendingPathComponent("user"), includingPropertiesForKeys: keys)?.compactMap { $0 as? URL } ?? []) {
            if f.pathExtension == "icloud" { try? fm.startDownloadingUbiquitousItem(at: f); waiting += 1; continue }
            guard f.pathExtension == "json" else { continue }
            if (try? f.resourceValues(forKeys: Set(keys)))?.ubiquitousItemDownloadingStatus == .notDownloaded {
                try? fm.startDownloadingUbiquitousItem(at: f); waiting += 1; continue
            }
            if let d = try? Data(contentsOf: f), let e = try? JSONDecoder().decode(CreatorChoices.Event.self, from: d) { events.append(e) }
        }
        return (events, waiting)
    }
}
