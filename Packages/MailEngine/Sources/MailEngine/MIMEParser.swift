import Foundation

/// A message as parsed from its raw RFC 5322 / MIME source. Everything here came from the sender:
/// treat it as untrusted.
public struct ParsedMessage: Sendable, Equatable {
    public var messageID: String?
    public var inReplyTo: String?
    public var references: [String] = []
    public var subject = ""
    public var from: Contact?
    public var to: [Contact] = []
    public var cc: [Contact] = []
    public var date: Date?
    public var textBody: String?
    public var htmlBody: String?
    public var attachments: [ParsedAttachment] = []
    /// `List-Unsubscribe` present: a mailing list the user can leave.
    public var hasListUnsubscribe = false
    /// `Precedence: bulk/list` or `List-Id`: automated mail.
    public var isBulk = false

    public init() {}

    /// Plain text for previews and search: the text part, or the HTML part stripped.
    public var plainText: String {
        if let textBody, !textBody.isEmpty { return textBody }
        guard let htmlBody else { return "" }
        return MessageBody.html(htmlBody).plainText
    }
}

public struct ParsedAttachment: Sendable, Equatable {
    public var filename: String
    public var contentType: String
    public var byteCount: Int
    /// For inline images referenced as `cid:` from the HTML.
    public var contentID: String?
    public var isInline: Bool
}

/// RFC 5322 + MIME (RFC 2045–2047, 2231) parser for display, search and threading.
/// Lenient on malformed input: it never throws, it degrades to what it can read.
public enum MIMEParser {
    public static func parse(_ data: Data) -> ParsedMessage {
        let entity = Entity(data)
        var message = ParsedMessage()
        let headers = entity.headers
        message.messageID = headers.first("message-id").flatMap(MessageIDs.first)
        message.inReplyTo = headers.first("in-reply-to").flatMap(MessageIDs.first)
        message.references = headers.first("references").map(MessageIDs.all) ?? []
        message.subject = headers.first("subject").map(EncodedWords.decode)?.collapsingWhitespace ?? ""
        message.from = headers.first("from").flatMap { Addresses.parse($0).first }
        message.to = headers.first("to").map(Addresses.parse) ?? []
        message.cc = headers.first("cc").map(Addresses.parse) ?? []
        message.date = headers.first("date").flatMap(Dates.parse)
        message.hasListUnsubscribe = headers.first("list-unsubscribe") != nil
        let precedence = headers.first("precedence")?.lowercased() ?? ""
        message.isBulk = ["bulk", "list", "junk"].contains(precedence) || headers.first("list-id") != nil
        collect(entity, into: &message)
        return message
    }

    /// Walks the MIME tree: the first plain and HTML bodies win, everything else is an attachment.
    private static func collect(_ entity: Entity, into message: inout ParsedMessage) {
        let type = entity.contentType
        if type.mediaType.hasPrefix("multipart/"), let boundary = type.parameters["boundary"] {
            for part in entity.parts(boundary: boundary) { collect(part, into: &message) }
            return
        }
        let disposition = entity.headers.first("content-disposition").map(HeaderValue.init)
        let filename = disposition?.parameters["filename"] ?? type.parameters["name"]
        let isAttachment = disposition?.value.lowercased() == "attachment" || filename != nil
            || type.mediaType == "message/rfc822"
        if !isAttachment, type.mediaType == "text/plain", message.textBody == nil {
            message.textBody = entity.decodedText(charset: type.parameters["charset"])
        } else if !isAttachment, type.mediaType == "text/html", message.htmlBody == nil {
            message.htmlBody = entity.decodedText(charset: type.parameters["charset"])
        } else if isAttachment || !type.mediaType.hasPrefix("text/") {
            let contentID = entity.headers.first("content-id").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }
            message.attachments.append(ParsedAttachment(
                filename: filename.map(EncodedWords.decode) ?? defaultName(for: type.mediaType),
                contentType: type.mediaType, byteCount: entity.decodedBody().count, contentID: contentID,
                isInline: disposition?.value.lowercased() == "inline" || (disposition == nil && contentID != nil)))
        }
    }

    private static func defaultName(for mediaType: String) -> String {
        mediaType == "message/rfc822" ? "Forwarded message.eml" : "Attachment"
    }
}

// MARK: - Entity

/// One MIME entity: headers and a body, possibly multipart.
struct Entity {
    let headers: Headers
    let body: Data

    init(_ data: Data) {
        let bytes = [UInt8](data)
        // Headers end at the first empty line (CRLF CRLF, or LF LF from lenient senders).
        var split = bytes.count
        var bodyStart = bytes.count
        var index = 0
        while index < bytes.count {
            if bytes[index] == 0x0A {
                let next = index + 1
                if next < bytes.count, bytes[next] == 0x0A { split = index; bodyStart = next + 1; break }
                if next + 1 < bytes.count, bytes[next] == 0x0D, bytes[next + 1] == 0x0A { split = index; bodyStart = next + 2; break }
            }
            index += 1
        }
        headers = Headers(Data(bytes[0..<min(split, bytes.count)]))
        body = bodyStart < bytes.count ? Data(bytes[bodyStart...]) : Data()
    }

    var contentType: HeaderValue {
        headers.first("content-type").map(HeaderValue.init) ?? HeaderValue("text/plain; charset=us-ascii")
    }

    func parts(boundary: String) -> [Entity] {
        let delimiter = Array(("--" + boundary).utf8)
        let bytes = [UInt8](body)
        var parts: [Entity] = []
        var partStart: Int?
        var lineStart = 0
        var closed = false
        while lineStart <= bytes.count {
            let lineEnd = bytes[lineStart...].firstIndex(of: 0x0A) ?? bytes.count
            let line = bytes[lineStart..<lineEnd]
            if line.starts(with: delimiter) {
                if let start = partStart {
                    // The CRLF before a delimiter belongs to the delimiter, not to the part.
                    var end = lineStart
                    if end > start, bytes[end - 1] == 0x0A { end -= 1 }
                    if end > start, bytes[end - 1] == 0x0D { end -= 1 }
                    parts.append(Entity(Data(bytes[start..<max(start, end)])))
                }
                let rest = line.dropFirst(delimiter.count)
                if rest.starts(with: [0x2D, 0x2D]) {  // closing "--boundary--"
                    closed = true
                    break
                }
                partStart = lineEnd + 1
            }
            lineStart = lineEnd + 1
        }
        // A truncated message without its closing delimiter still yields its last part.
        if !closed, let start = partStart, start < bytes.count { parts.append(Entity(Data(bytes[start...]))) }
        return parts
    }

    func decodedBody() -> Data {
        switch headers.first("content-transfer-encoding")?.lowercased().trimmingCharacters(in: .whitespaces) {
        case "base64":
            let compact = String(decoding: body, as: UTF8.self).filter { !$0.isWhitespace }
            return Data(base64Encoded: compact, options: .ignoreUnknownCharacters) ?? Data()
        case "quoted-printable":
            return QuotedPrintable.decode(body)
        default:
            return body
        }
    }

    func decodedText(charset: String?) -> String {
        Charsets.string(from: decodedBody(), charset: charset)
    }
}

/// Header fields, unfolded, in order. Names are case-insensitive.
struct Headers {
    private(set) var fields: [(name: String, value: String)] = []

    init(_ data: Data) {
        let text = Charsets.string(from: data, charset: "utf-8")
        var current: (name: String, value: String)?
        // Split on the scalar: as a Character, "\r\n" is one grapheme and never equals "\n".
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            if let first = line.first, first == " " || first == "\t" {
                current?.value += " " + line.trimmingCharacters(in: .whitespaces)
                continue
            }
            if let current { fields.append(current) }
            guard let colon = line.firstIndex(of: ":") else { current = nil; continue }
            current = (line[..<colon].lowercased(), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        if let current { fields.append(current) }
    }

    func first(_ name: String) -> String? { fields.first { $0.name == name }?.value }
}

/// `type/subtype; key=value; key*=charset''percent-encoded`.
struct HeaderValue {
    let value: String
    var parameters: [String: String] = [:]

    var mediaType: String { value.lowercased() }

    init(_ raw: String) {
        let pieces = Self.split(raw)
        value = pieces.first?.trimmingCharacters(in: .whitespaces) ?? ""
        var continuations: [String: [Int: String]] = [:]
        for piece in pieces.dropFirst() {
            guard let equals = piece.firstIndex(of: "=") else { continue }
            var key = piece[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var value = piece[piece.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
            }
            let extended = key.hasSuffix("*")
            if extended { key.removeLast() }
            if extended { value = Self.decodeRFC2231(value) }
            // RFC 2231 continuations: name*0, name*1…
            if let star = key.lastIndex(of: "*"), let order = Int(key[key.index(after: star)...]) {
                continuations[String(key[..<star]), default: [:]][order] = value
            } else {
                parameters[key] = value
            }
        }
        for (key, parts) in continuations where parameters[key] == nil {
            parameters[key] = parts.keys.sorted().compactMap { parts[$0] }.joined()
        }
    }

    /// Splits on semicolons outside quotes.
    private static func split(_ raw: String) -> [String] {
        var pieces: [String] = []
        var current = ""
        var quoted = false
        for character in raw {
            if character == "\"" { quoted.toggle() }
            if character == ";", !quoted {
                pieces.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        pieces.append(current)
        return pieces
    }

    private static func decodeRFC2231(_ value: String) -> String {
        let parts = value.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return value.removingPercentEncoding ?? value }
        let bytes = Data(percentDecoding: String(parts[2]))
        return Charsets.string(from: bytes, charset: String(parts[0]))
    }
}

// MARK: - Encodings

enum QuotedPrintable {
    static func decode(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x3D {  // "="
                if index + 1 < bytes.count, bytes[index + 1] == 0x0A { index += 2; continue }  // soft break (LF)
                if index + 2 < bytes.count, bytes[index + 1] == 0x0D, bytes[index + 2] == 0x0A { index += 3; continue }
                if index + 2 < bytes.count, let value = UInt8(String(bytes: bytes[(index + 1)...(index + 2)], encoding: .ascii) ?? "", radix: 16) {
                    output.append(value)
                    index += 3
                    continue
                }
            }
            output.append(byte)
            index += 1
        }
        return Data(output)
    }
}

/// RFC 2047 `=?charset?B|Q?text?=` in headers.
public enum EncodedWords {
    static let pattern = try! NSRegularExpression(pattern: #"=\?([^?\s]+)\?([BbQq])\?([^?]*)\?="#)

    public static func decode(_ header: String) -> String {
        let text = header as NSString
        let matches = pattern.matches(in: header, range: NSRange(location: 0, length: text.length))
        guard !matches.isEmpty else { return header }
        var result = ""
        var cursor = 0
        for match in matches {
            let gap = text.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            // Whitespace between two encoded words is not part of the text.
            if !(cursor > 0 && gap.allSatisfy(\.isWhitespace)) { result += gap }
            let charset = text.substring(with: match.range(at: 1))
            let encoding = text.substring(with: match.range(at: 2)).uppercased()
            let payload = text.substring(with: match.range(at: 3))
            let bytes: Data
            if encoding == "B" {
                bytes = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) ?? Data()
            } else {
                bytes = QuotedPrintable.decode(Data(payload.replacingOccurrences(of: "_", with: " ").utf8))
            }
            result += Charsets.string(from: bytes, charset: charset)
            cursor = match.range.location + match.range.length
        }
        result += text.substring(from: cursor)
        return result
    }
}

enum Charsets {
    /// Decodes with the declared charset, then UTF-8, then Latin-1, which never fails.
    static func string(from data: Data, charset: String?) -> String {
        if let charset, let encoding = encoding(named: charset), let text = String(data: data, encoding: encoding) {
            return text
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    static func encoding(named name: String) -> String.Encoding? {
        let cleaned = name.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased()
        if cleaned == "utf8" { return .utf8 }
        let cf = CFStringConvertIANACharSetNameToEncoding(cleaned as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }
}

// MARK: - Addresses, ids, dates

public enum Addresses {
    /// `"Name" <a@b>`, `Name <a@b>`, `a@b`, `a@b (Name)`, groups `team: a@b, c@d;`.
    public static func parse(_ raw: String) -> [Contact] {
        split(EncodedWords.decode(raw)).compactMap(parseOne)
    }

    private static func parseOne(_ raw: String) -> Contact? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if let colon = text.firstIndex(of: ":"), !text[..<colon].contains("<"), !text[..<colon].contains("@") {
            text = String(text[text.index(after: colon)...]).trimmingCharacters(in: CharacterSet(charactersIn: " ;"))
        }
        if let open = text.lastIndex(of: "<"), let close = text.lastIndex(of: ">"), open < close {
            let address = text[text.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            var name = text[..<open].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\""), name.hasSuffix("\""), name.count >= 2 { name = String(name.dropFirst().dropLast()) }
            guard address.contains("@") else { return nil }
            return Contact(name: name.isEmpty ? address : name, address: address)
        }
        var address = text
        var name = ""
        if let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close {
            name = String(text[text.index(after: open)..<close])
            address = text[..<open].trimmingCharacters(in: .whitespaces)
        }
        guard address.contains("@"), !address.contains(" ") else { return nil }
        return Contact(name: name.isEmpty ? address : name, address: address)
    }

    /// Commas separate addresses except inside quotes, angle brackets or comments.
    private static func split(_ raw: String) -> [String] {
        var pieces: [String] = []
        var current = ""
        var quoted = false
        var depth = 0
        for character in raw {
            switch character {
            case "\"": quoted.toggle()
            case "<", "(": if !quoted { depth += 1 }
            case ">", ")": if !quoted { depth = max(0, depth - 1) }
            default: break
            }
            if character == ",", !quoted, depth == 0 {
                pieces.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        pieces.append(current)
        return pieces
    }
}

public enum MessageIDs {
    static let pattern = try! NSRegularExpression(pattern: #"<([^<>\s]+)>"#)

    public static func all(_ raw: String) -> [String] {
        let text = raw as NSString
        return pattern.matches(in: raw, range: NSRange(location: 0, length: text.length)).map {
            text.substring(with: $0.range(at: 1)).lowercased()
        }
    }

    public static func first(_ raw: String) -> String? {
        all(raw).first ?? raw.trimmingCharacters(in: .whitespaces).lowercased().nilIfEmpty
    }
}

public enum Dates {
    static let formats = [
        "EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm Z",
        "EEE, d MMM yy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz",
    ]

    public static func parse(_ raw: String) -> Date? {
        // Drop trailing comments like "(UTC)" and collapse runs of spaces.
        let cleaned = raw.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression).collapsingWhitespace
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) { return date }
        }
        return nil
    }
}

extension String {
    var collapsingWhitespace: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Data {
    init(percentDecoding text: String) {
        var bytes: [UInt8] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "%", let end = text.index(index, offsetBy: 3, limitedBy: text.endIndex),
                let value = UInt8(text[text.index(after: index)..<end], radix: 16)
            {
                bytes.append(value)
                index = end
            } else {
                bytes.append(contentsOf: Array(String(character).utf8))
                index = text.index(after: index)
            }
        }
        self.init(bytes)
    }
}
