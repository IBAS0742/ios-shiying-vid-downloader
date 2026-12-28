import Foundation

enum CustomLink {
    private static let mediaExtensions: Set<String> = [
        "mp4", "m4v", "mov", "ts", "webm", "mkv", "m3u8",
    ]

    /// A direct http(s) link to a video file or an HLS playlist.
    static func isCustomMediaURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return false
        }
        let ext = url.pathExtension.lowercased()
        if mediaExtensions.contains(ext) { return true }
        return url.absoluteString.lowercased().contains(".m3u8")
    }

    static func isHLS(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8" || url.absoluteString.lowercased().contains(".m3u8")
    }

    /// Stable identity for de-duplication; the full URL is fine for custom links.
    static func videoID(for url: URL) -> String {
        "custom:" + url.absoluteString
    }
}