import AVFoundation
import PlazaCore
import VideoToolbox

/// Hands AVPlayer a master playlist that lists only the highest resolution. It lives in memory for one play.
final class TopQualityAsset: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    let asset: AVURLAsset
    let height: Int
    private let playlist: Data

    /// YouTube has 1440p and 4K only as VP9, which macOS keeps off for apps until they ask.
    private static let vp9: Bool = {
        VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)
        return VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9)
    }()
    private static let av1 = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)

    static func canPlay(_ codec: String) -> Bool {
        switch codec {
        case "vp09": vp9
        case "av01": av1
        case "vp8", "vp08": false
        default: true
        }
    }

    /// Nil when the stream has no versions to choose from; the caller then plays the address as it is.
    static func make(_ url: URL, headers: [String: String] = [:], options: [String: Any] = [:]) async -> TopQualityAsset? {
        var q = URLRequest(url: url, timeoutInterval: 15)
        for (k, v) in headers { q.setValue(v, forHTTPHeaderField: k) }
        if let c = options[AVURLAssetHTTPCookiesKey] as? [HTTPCookie] {
            // Only the cookies meant for this very host.
            let mine = c.filter { let d = $0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain; return url.host == d || url.host?.hasSuffix("." + d) == true }
            for (k, v) in HTTPCookie.requestHeaderFields(with: mine) { q.setValue(v, forHTTPHeaderField: k) }
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, r) = try? await session.data(for: q), (r as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000,
              let cut = TopQuality.master(String(decoding: data, as: UTF8.self), base: r.url ?? url, canPlay: canPlay) else { return nil }
        return TopQualityAsset(Data(cut.text.utf8), cut.height, options)
    }

    private init(_ d: Data, _ h: Int, _ options: [String: Any]) {
        playlist = d; height = h
        asset = AVURLAsset(url: URL(string: "plaza-top://master.m3u8")!, options: options)
        super.init()
        asset.resourceLoader.setDelegate(self, queue: DispatchQueue(label: "plaza.top"))
    }

    func resourceLoader(_ l: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource q: AVAssetResourceLoadingRequest) -> Bool {
        guard q.request.url?.scheme == "plaza-top" else { return false }
        q.contentInformationRequest?.contentType = "public.m3u-playlist"
        q.contentInformationRequest?.contentLength = Int64(playlist.count)
        q.dataRequest?.respond(with: playlist)
        q.finishLoading()
        return true
    }
}
