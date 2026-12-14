import Foundation

public struct RemoteResource: Hashable, Sendable {
    public var url: URL
    /// A heuristic, never a claim: tiny images and known measurement hosts.
    public var isLikelyTracker: Bool
}

/// Lists what an HTML message would fetch from the network if it were allowed to.
/// The reader blocks every http(s) request with a content rule; this tells the user what was stopped.
public enum RemoteContent {
    static let sourcePattern = try! NSRegularExpression(
        pattern: #"<(img|link|script|iframe|source|video|audio)\b[^>]*?\b(?:src|href)\s*=\s*["']?(https?://[^"'\s>]+)[^>]*>"#,
        options: [.caseInsensitive])
    static let cssURLPattern = try! NSRegularExpression(
        pattern: #"url\(\s*["']?(https?://[^"')\s]+)"#, options: [.caseInsensitive])
    static let trackerHints = ["pixel", "track", "open.", "beacon", "/o/", "mailmetrics", "analytics", "1x1"]

    public static func resources(in html: String) -> [RemoteResource] {
        let text = html as NSString
        let range = NSRange(location: 0, length: text.length)
        var found: [RemoteResource] = []
        for match in sourcePattern.matches(in: html, range: range) {
            let tag = text.substring(with: match.range).lowercased()
            guard let url = URL(string: text.substring(with: match.range(at: 2))) else { continue }
            let tiny = tag.contains("width=\"1\"") || tag.contains("height=\"1\"") || tag.contains("class=\"px\"")
            found.append(RemoteResource(url: url, isLikelyTracker: tiny || isTrackerLike(url)))
        }
        for match in cssURLPattern.matches(in: html, range: range) {
            guard let url = URL(string: text.substring(with: match.range(at: 1))) else { continue }
            found.append(RemoteResource(url: url, isLikelyTracker: isTrackerLike(url)))
        }
        var seen = Set<URL>()
        return found.filter { seen.insert($0.url).inserted }
    }

    static func isTrackerLike(_ url: URL) -> Bool {
        let text = url.absoluteString.lowercased()
        return trackerHints.contains { text.contains($0) }
    }
}
