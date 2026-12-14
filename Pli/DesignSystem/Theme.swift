import AppKit
import MailEngine
import SwiftUI

// The only place where raw visual values live. Views use these names, never literals.

/// Pli's brand values. Interface chrome prefers semantic system colours; these are for identity moments
/// (About window, icon-adjacent marks). The signature blue reaches the interface through AccentColor.
enum Brand {
    static let signatureBlue = Color(light: 0x1659D9, dark: 0x4A8AF4)
    static let deepBlue = Color(light: 0x0B245A, dark: 0x0B245A)
    static let neutralWhite = Color(light: 0xF5F5F7, dark: 0xF5F5F7)
    static let graphite = Color(light: 0x1D1D1F, dark: 0x1D1D1F)
    static let tagline = String(localized: "A better way to mail.")
    /// From the asset catalog: the system icon cache can serve a stale icon for days.
    static var appIcon: NSImage { NSImage(named: "AppIcon") ?? NSApp.applicationIconImage }
}

/// The three columns read as three planes: translucent navigation, a quiet list, a bright reading surface.
enum Surface {
    static let list = Color(light: 0xF5F5F7, dark: 0x1A1A1C)
    static let reader = Color(light: 0xFFFFFF, dark: 0x222225)
    static let raised = Color(light: 0xFFFFFF, dark: 0x2B2B2F)
}

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 6
    static let m: CGFloat = 8
    static let l: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 20
    static let xxxl: CGFloat = 28
}

enum Radius {
    static let badge: CGFloat = 4.5
    static let control: CGFloat = 7
    static let card: CGFloat = 11
    static let panel: CGFloat = 18
}

/// System font throughout; sizes tuned for a dense mail client at the macOS 13 pt base.
enum Typography {
    static func rowSender(unread: Bool) -> Font { .system(size: 13, weight: unread ? .semibold : .medium) }
    static func rowSubject(unread: Bool) -> Font { .system(size: 12.5, weight: unread ? .medium : .regular) }
    static let rowPreview = Font.system(size: 12)
    static let rowMeta = Font.system(size: 11).monospacedDigit()
    static let badge = Font.system(size: 10.5, weight: .semibold)
    static let caption = Font.system(size: 11)
    static let captionStrong = Font.system(size: 11, weight: .semibold)
    static let sectionHeader = Font.system(size: 11, weight: .semibold)
    static let control = Font.system(size: 12, weight: .medium)
    static let readerSubject = Font.system(size: 20, weight: .semibold)
    static let readerSender = Font.system(size: 13.5, weight: .semibold)
    static let readerBody = Font.system(size: 14)
    static let code = Font.system(size: 21, weight: .semibold, design: .monospaced)
    static let paletteField = Font.system(size: 17)
}

extension Color {
    /// A colour with explicit light and dark values, resolved by AppKit per appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }

    /// Hairlines and quiet fills that read the same weight in both appearances.
    static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.08)
    })
    /// Lighter than `hairline`: list separators and in-column dividers.
    static let separatorSoft = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0, alpha: 0.055)
    })
    static let quietFill = Color.primary.opacity(0.05)
    static let hoverFill = Color.primary.opacity(0.07)
    static let pressedFill = Color.primary.opacity(0.12)
}

private extension NSColor {
    /// `0xRRGGBB`.
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Account identities: calm, saturated enough to tell apart at 12 pt, never neon.
enum AccountPalette {
    static let colors: [Color] = [
        Color(light: 0x3F9A6E, dark: 0x4FB383),  // sage
        Color(light: 0x3A78D6, dark: 0x5A93EA),  // ocean
        Color(light: 0xD9822B, dark: 0xEC9A45),  // amber
        Color(light: 0x8A58C9, dark: 0xA57AE0),  // plum
        Color(light: 0xD45D4C, dark: 0xE77A6A),  // coral
        Color(light: 0x23969A, dark: 0x3CB2B5),  // teal
        Color(light: 0xC8517F, dark: 0xDE6F98),  // rose
        Color(light: 0x5F6B7A, dark: 0x8A96A5),  // graphite
    ]

    static func color(_ index: Int) -> Color { colors[index % colors.count] }
}

extension Account {
    var color: Color { AccountPalette.color(paletteIndex) }
}

extension MessageTag {
    var title: String {
        switch self {
        case .code: String(localized: "Code")
        case .needsReply: String(localized: "Needs Reply")
        case .receipt: String(localized: "Receipt")
        case .travel: String(localized: "Travel")
        case .newsletter: String(localized: "Newsletter")
        case .security: String(localized: "Security")
        }
    }

    var folderTitle: String {
        switch self {
        case .code: String(localized: "Codes & Links")
        case .needsReply: String(localized: "Needs Reply")
        case .receipt: String(localized: "Receipts")
        case .travel: String(localized: "Travel")
        case .newsletter: String(localized: "Newsletters")
        case .security: String(localized: "Security")
        }
    }

    var symbol: String {
        switch self {
        case .code: "key.fill"
        case .needsReply: "arrowshape.turn.up.left.fill"
        case .receipt: "doc.text.fill"
        case .travel: "airplane"
        case .newsletter: "newspaper.fill"
        case .security: "lock.shield.fill"
        }
    }

    /// Outline variant for the sidebar, matching the mailbox icons' weight.
    var sidebarSymbol: String {
        switch self {
        case .code: "key"
        case .needsReply: "arrowshape.turn.up.left"
        case .receipt: "doc.text"
        case .travel: "airplane"
        case .newsletter: "newspaper"
        case .security: "lock.shield"
        }
    }

    /// Semantic tints use system colours so they track appearance and contrast settings.
    var tint: Color {
        switch self {
        case .code: .teal
        case .needsReply: .blue
        case .receipt: .green
        case .travel: .cyan
        case .newsletter: .indigo
        case .security: .orange
        }
    }
}

extension InboxCategory {
    var title: String {
        switch self {
        case .primary: String(localized: "Primary")
        case .updates: String(localized: "Updates")
        case .promotions: String(localized: "Promotions")
        case .social: String(localized: "Social")
        }
    }
}

extension Mailbox {
    var title: String {
        switch self {
        case .inbox: String(localized: "Inbox")
        case .snoozed: String(localized: "Snoozed")
        case .drafts: String(localized: "Drafts")
        case .sent: String(localized: "Sent")
        case .archive: String(localized: "Archive")
        case .junk: String(localized: "Junk")
        case .trash: String(localized: "Trash")
        }
    }

    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .snoozed: "clock"
        case .drafts: "doc"
        case .sent: "paperplane"
        case .archive: "archivebox"
        case .junk: "xmark.bin"
        case .trash: "trash"
        }
    }
}

extension MailProvider {
    var symbol: String {
        switch self {
        case .iCloud: "icloud.fill"
        case .gmail: "envelope.fill"
        case .fastmail: "bolt.fill"
        case .outlook: "tray.fill"
        case .proton: "lock.fill"
        case .imap: "server.rack"
        }
    }

    /// The provider's logo, used only to identify the account's provider. Generic IMAP has none.
    var logo: NSImage? { NSImage(named: "provider-\(rawValue)") }

    var tint: Color {
        switch self {
        case .iCloud: Color(light: 0x3B8FF0, dark: 0x5AA5F5)
        case .gmail: Color(light: 0xD8473B, dark: 0xEC6A5E)
        case .fastmail: Color(light: 0x2D6BCF, dark: 0x5288E0)
        case .outlook: Color(light: 0x0F6CBD, dark: 0x4C9BE0)
        case .proton: Color(light: 0x6D4AFF, dark: 0x8C70FF)
        case .imap: Color(light: 0x6B7380, dark: 0x9AA2AE)
        }
    }
}

extension Int {
    /// "2.4 MB", "860 KB".
    var formattedBytes: String { ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file) }
}
