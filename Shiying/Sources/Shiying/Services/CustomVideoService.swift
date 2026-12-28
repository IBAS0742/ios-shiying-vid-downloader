import Foundation

enum CustomVideoError: LocalizedError {
    case m3u8FetchFailed(String)
    case unsupportedEncryption
    case noSegments

    var errorDescription: String? {
        switch self {
        case .m3u8FetchFailed(let detail):
            return "无法读取 m3u8：\(detail)"
        case .unsupportedEncryption:
            return "暂不支持带 AES-128 加密的 m3u8 流"
        case .noSegments:
            return "m3u8 里没有可下载的视频分片"
        }
    }
}

/// Downloads an HLS (m3u8) stream: fetches the playlist, resolves a variant,
/// downloads every ts segment, then rewrites a local playlist that AVPlayer can
/// play offline without ffmpeg.
enum CustomVideoService {
    struct Segment {
        let duration: Double
        let url: URL
    }

    struct Variant {
        let bandwidth: Int
        let url: URL
    }

    static func downloadHLS(
        playlistURL: URL,
        itemID: UUID,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> Double {
        let segmentsDir = AppPaths.hlsSegmentsDirectory(for: itemID)
        try FileManager.default.createDirectory(at: segmentsDir, withIntermediateDirectories: true)

        var playlist = try await fetchText(playlistURL)
        var base = playlistURL

        if let variant = resolveBestVariant(in: playlist, base: base) {
            playlist = try await fetchText(variant.url)
            base = variant.url
        }

        let entries = try parseSegments(in: playlist, base: base)
        guard !entries.isEmpty else { throw CustomVideoError.noSegments }

        var names: [String] = []
        var totalDuration = 0.0
        for (index, entry) in entries.enumerated() {
            let data = try await fetchData(entry.url)
            let name = String(format: "seg%05d.ts", index)
            try data.write(to: segmentsDir.appendingPathComponent(name))
            names.append(name)
            totalDuration += entry.duration
            await progress(Double(index + 1) / Double(entries.count))
        }

        let rewritten = rewrite(entries: entries, names: names)
        try rewritten.write(to: AppPaths.hlsPlaylistURL(for: itemID), atomically: true, encoding: .utf8)
        return totalDuration
    }

    private static func fetchText(_ url: URL) async throws -> String {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              !data.isEmpty else {
            throw CustomVideoError.m3u8FetchFailed("HTTP 状态异常")
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }

    private static func fetchData(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CustomVideoError.m3u8FetchFailed("分片下载失败")
        }
        return data
    }

    static func resolveBestVariant(in text: String, base: URL) -> Variant? {
        let lines = text.components(separatedBy: .newlines)
        var best: Variant?
        var pendingBandwidth = 0

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXT-X-STREAM-INF") {
                pendingBandwidth = parseBandwidth(line)
            } else if !line.isEmpty, !line.hasPrefix("#"), pendingBandwidth > 0,
                      let url = URL(string: line, relativeTo: base)?.absoluteURL {
                let candidate = Variant(bandwidth: pendingBandwidth, url: url)
                if candidate.bandwidth > (best?.bandwidth ?? -1) {
                    best = candidate
                }
                pendingBandwidth = 0
            }
        }
        return best
    }

    private static func parseBandwidth(_ line: String) -> Int {
        guard let range = line.range(of: "BANDWIDTH=") else { return 0 }
        let rest = line[range.upperBound...]
        let digits = rest.prefix(while: { $0.isNumber })
        return Int(digits) ?? 0
    }

    static func parseSegments(in text: String, base: URL) throws -> [Segment] {
        guard text.contains("#EXTM3U") else {
            throw CustomVideoError.m3u8FetchFailed("不是有效的 m3u8 文件")
        }

        var result: [Segment] = []
        var pendingDuration = 0.0
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            if line.hasPrefix("#") {
                if line.hasPrefix("#EXTINF:") {
                    let body = line.dropFirst("#EXTINF:".count)
                    let value = body.split(separator: ",").first ?? ""
                    pendingDuration = Double(value) ?? 0
                } else if line.uppercased().contains("EXT-X-KEY"),
                          line.uppercased().contains("AES-128") {
                    throw CustomVideoError.unsupportedEncryption
                }
                continue
            }

            guard pendingDuration > 0 else { continue }
            guard let url = URL(string: line, relativeTo: base)?.absoluteURL else { continue }
            result.append(Segment(duration: pendingDuration, url: url))
            pendingDuration = 0
        }
        return result
    }

    private static func rewrite(entries: [Segment], names: [String]) -> String {
        let maxSegment = entries.map(\.duration).max() ?? 10
        var out = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:\(max(1, Int(maxSegment.rounded(.up))))\n#EXT-X-PLAYLIST-TYPE:VOD\n"
        for (index, entry) in entries.enumerated() {
            out += String(format: "#EXTINF:%.3f,\n", entry.duration)
            out += "segments/" + names[index] + "\n"
        }
        out += "#EXT-X-ENDLIST\n"
        return out
    }
}