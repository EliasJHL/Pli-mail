import Foundation
import MailEngine

extension StoredMessage {
    /// Stable identity for the interface; never reused across accounts.
    public var domainID: String { "store-\(id ?? 0)" }

    /// The interface's model for a stored message.
    public func domainMessage(role: MailboxRole?, attachments: [StoredAttachment], threadCount: Int) -> Message {
        let mailbox: Mailbox =
            switch role {
            case .inbox, nil: .inbox
            case .sent: .sent
            case .drafts: .drafts
            case .junk: .junk
            case .trash: .trash
            case .archive, .all, .flagged: .archive
            }
        let body: MessageBody = bodyHTML.map(MessageBody.html) ?? .text(bodyText ?? "")
        var tags: Set<MessageTag> = []
        if hasListUnsubscribe && isBulk { tags.insert(.newsletter) }
        return Message(
            id: domainID, accountID: accountId, mailbox: mailbox,
            sender: Contact(name: senderName.isEmpty ? senderAddress : senderName, address: senderAddress),
            recipients: recipients, subject: subject.isEmpty ? String(localized: "(No Subject)") : subject, body: body,
            date: date, isUnread: !isSeen, isFlagged: isFlagged,
            category: isBulk ? .updates : .primary, tags: tags,
            attachments: attachments.filter { !$0.isInline }.map {
                Attachment(name: $0.filename, byteCount: $0.byteCount, contentType: $0.contentType)
            },
            threadCount: threadCount, hasUnsubscribe: hasListUnsubscribe
        ).classified()
    }
}
