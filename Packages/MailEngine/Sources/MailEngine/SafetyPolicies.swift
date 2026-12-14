import Foundation

/// What to do when someone clicks a link inside a message. Mail content is untrusted:
/// only web and mail links leave the message; everything else is refused.
public enum LinkPolicy: Equatable, Sendable {
    case openInBrowser(URL)
    case compose(to: String)
    case block

    public static func decide(_ url: URL) -> LinkPolicy {
        switch url.scheme?.lowercased() {
        case "https", "http": .openInBrowser(url)
        case "mailto":
            .compose(to: String(url.absoluteString.dropFirst("mailto:".count).prefix { $0 != "?" }).removingPercentEncoding ?? "")
        default: .block  // javascript:, file:, data:, custom app schemes
        }
    }
}

extension VerificationCodeDetector {
    static let expiryPattern = try! NSRegularExpression(
        pattern: #"(?:expire[sd]?|valid|valable|vaut|expira|caduca|gültig|verfällt)\D{0,24}?(\d{1,3})\s*(minutes?|mins?|min|hours?|hrs?|h|heures?|minutos?|horas?|minuten|stunden?)\b"#,
        options: [.caseInsensitive])

    /// When quick-copy surfaces must stop offering a code. A stated lifetime wins; otherwise
    /// codes are treated as stale after 15 minutes, which covers almost every service.
    public static let defaultLifetime: TimeInterval = 15 * 60

    public static func expiry(subject: String, body: String, receivedAt: Date) -> Date {
        let text = subject + "\n" + body
        let range = NSRange(location: 0, length: (text as NSString).length)
        guard let match = expiryPattern.firstMatch(in: text, range: range),
            let amount = Double((text as NSString).substring(with: match.range(at: 1)))
        else { return receivedAt.addingTimeInterval(defaultLifetime) }
        let unit = (text as NSString).substring(with: match.range(at: 2)).lowercased()
        let hours = unit.hasPrefix("h") || unit.hasPrefix("stunde")
        return receivedAt.addingTimeInterval(amount * (hours ? 3600 : 60))
    }
}

extension Message {
    /// Quick-copy surfaces (menu bar, notch) offer a code only until it expires.
    public func activeCode(at now: Date = .now) -> VerificationCode? {
        guard let code = verificationCode else { return nil }
        let expiry = VerificationCodeDetector.expiry(subject: subject, body: body.plainText, receivedAt: date)
        return now < expiry ? code : nil
    }
}
