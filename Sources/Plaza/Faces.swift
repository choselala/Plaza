import AppKit
import PlazaCore
import Vision

/// A creator without a logo gets the clearest face from their latest pictures: found on this Mac by macOS, never named or sent anywhere.
enum Faces {
    static func picture(for c: Creator) async -> URL? {
        let file = Paths.cache.appendingPathComponent("faces/\(TopicSort.key(Item(source: .youtube, sourceID: c.id, title: "", creator: ""))).jpg")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        var best: (score: Double, image: CGImage)?
        for i in (c.new + c.saved).prefix(8) {
            let big = i.source == .youtube ? URL(string: "https://i.ytimg.com/vi/\(i.sourceID)/hq720.jpg") : i.thumbnail
            guard let big, let (d, a) = try? await URLSession.shared.data(from: big), (a as? HTTPURLResponse)?.statusCode == 200,
                  let src = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            let ask = VNDetectFaceCaptureQualityRequest()
            try? VNImageRequestHandler(cgImage: img).perform([ask])
            for f in ask.results ?? [] {
                let w = Double(img.width), h = Double(img.height), side = min(max(f.boundingBox.width * w, f.boundingBox.height * h) * 1.9, min(w, h))
                guard f.boundingBox.width * w > 90 else { continue }
                let x = min(max(0, f.boundingBox.midX * w - side / 2), w - side), y = min(max(0, (1 - f.boundingBox.midY) * h - side / 2), h - side)
                let score = Double(f.faceCaptureQuality ?? 0) + min(0.4, f.boundingBox.width)
                if score > best?.score ?? 0.35, let crop = img.cropping(to: CGRect(x: x, y: y, width: side, height: side)) { best = (score, crop) }
            }
        }
        guard let best, let jpg = NSBitmapImageRep(cgImage: best.image).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { return nil }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? jpg.write(to: file, options: .atomic)) == nil ? nil : file
    }
}
