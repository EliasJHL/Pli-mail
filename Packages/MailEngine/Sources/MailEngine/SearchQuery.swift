import Foundation

/// A search typed the way people talk: "otp from harbor", "unread with attachments today",
/// "parcel ordr delivred". Filler words drop out; plurals and one-letter typos still match.
public struct SearchQuery: Equatable, Sendable {
    public enum DateRange: Equatable, Sendable { case today, yesterday, thisWeek }

    public var terms: [String] = []
    public var sender: String?
    public var unreadOnly = false
    public var flaggedOnly = false
    public var withAttachments = false
    public var tag: MessageTag?
    public var dateRange: DateRange?

    static let stopWords: Set<String> = [
        "a", "an", "the", "with", "in", "to", "of", "for", "and", "my", "me", "show", "find", "all",
        "mail", "mails", "email", "emails", "message", "messages", "about",
    ]

    public init(_ text: String) {
        var words = text.split(whereSeparator: \.isWhitespace).map { Self.fold(String($0)) }[...]
        while let word = words.popFirst() {
            switch word {
            case "from":
                if let name = words.popFirst() { sender = name }
            case "unread", "new": unreadOnly = true
            case "flagged", "starred", "important": flaggedOnly = true
            case "attachment", "attachments", "attached", "files": withAttachments = true
            case "today": dateRange = .today
            case "yesterday": dateRange = .yesterday
            case "week": dateRange = .thisWeek
            case "this" where words.first == "week": continue
            case "otp", "code", "codes", "2fa": tag = .code
            case "receipt", "receipts": tag = .receipt
            case "newsletter", "newsletters": tag = .newsletter
            case _ where Self.stopWords.contains(word): continue
            default: terms.append(word)
            }
        }
    }

    public var isEmpty: Bool { self == SearchQuery("") }

    public func matches(_ message: Message, now: Date = .now, calendar: Calendar = .current) -> Bool {
        if unreadOnly, !message.isUnread { return false }
        if flaggedOnly, !message.isFlagged { return false }
        if withAttachments, message.attachments.isEmpty { return false }
        if let tag, !message.classified().tags.contains(tag) { return false }
        if let dateRange, !Self.date(message.date, isIn: dateRange, now: now, calendar: calendar) { return false }

        if let sender {
            let senderWords = Self.words(in: message.sender.name + " " + message.sender.address)
            guard senderWords.contains(where: { Self.word($0, matches: sender) }) else { return false }
        }
        guard !terms.isEmpty else { return true }
        let haystack = Self.words(
            in: [message.sender.name, message.sender.address, message.subject, message.body.plainText].joined(separator: " ")
        )
        return terms.allSatisfy { term in haystack.contains { Self.word($0, matches: term) } }
    }

    // MARK: - Matching

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .punctuationCharacters)
    }

    static func words(in text: String) -> [String] {
        fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    static func word(_ word: String, matches term: String) -> Bool {
        if word.hasPrefix(term) || stem(word) == stem(term) { return true }
        guard term.count >= 4 else { return false }
        // One typo allowed, compared against the word cut to the term's length (+1 for a missing letter).
        return editDistance(term, String(word.prefix(term.count + 1))) <= 1 || editDistance(term, word) <= 1
    }

    static func stem(_ word: String) -> String {
        for suffix in ["ies", "es", "s"] where word.count > suffix.count + 2 && word.hasSuffix(suffix) {
            return String(word.dropLast(suffix.count))
        }
        return word
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous[b.count]
    }

    static func date(_ date: Date, isIn range: DateRange, now: Date, calendar: Calendar) -> Bool {
        switch range {
        case .today: calendar.isDate(date, inSameDayAs: now)
        case .yesterday: calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: -1, to: now) ?? now)
        case .thisWeek: calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear)
        }
    }
}
