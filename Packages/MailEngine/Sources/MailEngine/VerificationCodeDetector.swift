import Foundation

/// Finds a one-time sign-in or verification code in a message.
///
/// Deterministic on purpose: it runs on every incoming message, must never send
/// content anywhere, and its mistakes must be reproducible in a test.
public enum VerificationCodeDetector {
    static let keywords = [
        "code", "verification", "verify", "otp", "passcode", "one-time", "one time", "sign-in", "sign in",
        "login", "log in", "2fa", "two-factor", "security code", "pin",
        "vérification", "connexion", "código", "verificación", "bestätigung", "anmeldecode",
    ]

    /// Keywords that only mean "sign-in code" when nothing says "promotion".
    static let weakKeywords: Set<String> = ["code", "pin"]
    static let promotionMarkers = ["promo", "coupon", "discount", "% off", "voucher", "gift card"]

    /// Words that, right before a number, mean it is not a code.
    static let disqualifiers = [
        "ending", "ending in", "order", "invoice", "account", "card", "ref", "reference", "booking", "flight", "seat",
        "gate", "room", "tracking", "zip", "postal", "suite", "no.", "#",
    ]

    static let candidatePattern = try! NSRegularExpression(
        pattern: #"(?<![\w$€£#+./:-])(\d{3}[ -]\d{3}|\d{4,8}|[A-Z0-9]{6,8})(?![\w%$€£/:]|[.,]\d)"#
    )

    /// Keyword and code must sit close together, or the match is a coincidence.
    static let maxDistance = 120

    public static func detect(subject: String, body: String) -> VerificationCode? {
        let text = subject + "\n" + body
        let lower = text.lowercased()
        let hits = keywords.map { ($0, offsets(of: $0, in: lower)) }.filter { !$0.1.isEmpty }
        let onlyWeak = hits.allSatisfy { weakKeywords.contains($0.0) }
        guard !hits.isEmpty, !(onlyWeak && promotionMarkers.contains { lower.contains($0) }) else { return nil }
        let keywordOffsets = hits.flatMap(\.1)

        let nsText = text as NSString
        var best: (code: String, score: Int)?
        for match in candidatePattern.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            let raw = nsText.substring(with: match.range)
            let value = raw.filter { $0 != " " && $0 != "-" }
            guard isPlausible(value), !isDisqualified(before: match.range.location, in: nsText),
                !isPartOfLongerNumber(match.range, in: nsText)
            else { continue }

            let distance = keywordOffsets.map { abs($0 - match.range.location) }.min() ?? .max
            guard distance <= maxDistance else { continue }
            // Six digits is by far the most common shape; break ties towards it.
            let score = distance + (value.count == 6 ? 0 : 15)
            if best == nil || score < best!.score { best = (value, score) }
        }
        return best.map { VerificationCode(value: $0.code) }
    }

    static func isPlausible(_ value: String) -> Bool {
        let digits = value.filter(\.isNumber).count
        guard digits > 0 else { return false }  // a word in capitals, not a code
        if digits == value.count, value.count == 4, let year = Int(value), (1900...2099).contains(year) { return false }
        if digits < value.count, digits < 2 { return false }  // "SAVE20"-like promo words still pass; "HELLO1" does not
        return true
    }

    static func isDisqualified(before location: Int, in text: NSString) -> Bool {
        let start = max(0, location - 16)
        let prefix = text.substring(with: NSRange(location: start, length: location - start))
            .lowercased().trimmingCharacters(in: .whitespaces)
        return disqualifiers.contains { prefix.hasSuffix($0) || prefix.hasSuffix($0 + ":") }
    }

    /// "+1 415 555 0134" holds "415 555", which is not a code.
    static func isPartOfLongerNumber(_ range: NSRange, in text: NSString) -> Bool {
        func character(at index: Int) -> Character? {
            guard index >= 0, index < text.length else { return nil }
            return Character(text.substring(with: NSRange(location: index, length: 1)))
        }
        let before = character(at: range.location - 1) == " " ? character(at: range.location - 2) : nil
        let after = character(at: range.upperBound) == " " ? character(at: range.upperBound + 1) : nil
        return before?.isNumber == true || before == "+" || after?.isNumber == true
    }

    /// Whole-word offsets (UTF-16), so "pin" does not match "shipping".
    static func offsets(of needle: String, in haystack: String) -> [Int] {
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: needle) + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(location: 0, length: (haystack as NSString).length)
        return regex.matches(in: haystack, range: range).map(\.range.location)
    }
}
