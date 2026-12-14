import Foundation

/// One token of an IMAP response (RFC 9051 §4).
public indirect enum IMAPValue: Equatable, Sendable {
    case atom(String)
    case string(Data)
    case list([IMAPValue])

    /// Atom or string as text; `NIL` reads as nil.
    var text: String? {
        switch self {
        case .atom(let atom): atom.uppercased() == "NIL" ? nil : atom
        case .string(let data): String(decoding: data, as: UTF8.self)
        case .list: nil
        }
    }

    var number: Int64? { text.flatMap { Int64($0) } }

    var list: [IMAPValue]? {
        if case .list(let values) = self { return values }
        return nil
    }

    var data: Data? {
        switch self {
        case .string(let data): data
        case .atom(let atom): Data(atom.utf8)
        case .list: nil
        }
    }
}

/// A complete response: its line plus any literals it carries.
struct IMAPResponse: Sendable {
    let bytes: [UInt8]
    let values: [IMAPValue]

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
        var tokenizer = Tokenizer(bytes: bytes)
        values = tokenizer.values(closing: nil)
    }

    var tag: String? { values.first?.text }

    /// Text after `tag STATUS`, e.g. `[UIDVALIDITY 42] UIDs valid`.
    var text: String { String(decoding: bytes, as: UTF8.self) }

    /// `[NAME value]` response code, e.g. UIDVALIDITY or UIDNEXT.
    func code(_ name: String) -> String? {
        guard let range = text.range(of: "[\(name) ", options: .caseInsensitive),
            let end = text[range.upperBound...].firstIndex(of: "]")
        else { return nil }
        return String(text[range.upperBound..<end])
    }
}

struct Tokenizer {
    let bytes: [UInt8]
    var index = 0

    mutating func values(closing: UInt8?) -> [IMAPValue] {
        var out: [IMAPValue] = []
        while index < bytes.count {
            switch bytes[index] {
            case 0x20, 0x0D, 0x0A:
                index += 1
            case 0x28:  // (
                index += 1
                out.append(.list(values(closing: 0x29)))
            case 0x29:  // )
                index += 1
                if closing == 0x29 { return out }
            case 0x22:  // "
                out.append(.string(quoted()))
            case 0x7B:  // {
                if let literal = literal() { out.append(.string(literal)) } else { out.append(.atom(atom())) }
            default:
                out.append(.atom(atom()))
            }
        }
        return out
    }

    private mutating func atom() -> String {
        let start = index
        // Brackets keep `BODY[]` and response codes in one atom.
        var depth = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x5B { depth += 1 }
            if byte == 0x5D { depth = max(0, depth - 1) }
            if depth == 0, byte == 0x20 || byte == 0x28 || byte == 0x29 || byte == 0x0D || byte == 0x0A { break }
            index += 1
        }
        if index == start { index += 1 }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    private mutating func quoted() -> Data {
        index += 1
        var out: [UInt8] = []
        while index < bytes.count, bytes[index] != 0x22 {
            if bytes[index] == 0x5C, index + 1 < bytes.count { index += 1 }
            out.append(bytes[index])
            index += 1
        }
        index += 1
        return Data(out)
    }

    /// `{n}\r\n` followed by n raw bytes.
    private mutating func literal() -> Data? {
        guard let close = bytes[index...].firstIndex(of: 0x7D) else { return nil }
        let digits = bytes[(index + 1)..<close].filter { $0 != 0x2B }  // tolerate `{n+}`
        guard let count = Int(String(decoding: digits, as: UTF8.self)) else { return nil }
        var start = close + 1
        if start < bytes.count, bytes[start] == 0x0D { start += 1 }
        if start < bytes.count, bytes[start] == 0x0A { start += 1 }
        let end = min(bytes.count, start + count)
        index = end
        return Data(bytes[start..<end])
    }
}

/// Decodes the modified UTF-7 of IMAP folder names (RFC 3501 §5.1.3), e.g. `Envoy&AOk-s`.
enum ModifiedUTF7 {
    static func decode(_ name: String) -> String {
        guard name.contains("&") else { return name }
        var out = ""
        var rest = Substring(name)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            guard let dash = rest[amp...].firstIndex(of: "-") else { return out + rest[amp...] }
            let encoded = rest[rest.index(after: amp)..<dash]
            if encoded.isEmpty {
                out += "&"
            } else {
                var base64 = encoded.replacingOccurrences(of: ",", with: "/")
                base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
                if let data = Data(base64Encoded: base64), let text = String(data: data, encoding: .utf16BigEndian) {
                    out += text
                } else {
                    out += rest[amp...dash]
                }
            }
            rest = rest[rest.index(after: dash)...]
        }
        return out + rest
    }
}
