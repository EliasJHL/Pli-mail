import Foundation
import MailEngine

/// Fictional mail for the visual phase. Every name, address, company and code is invented.
/// Dates are relative to launch so "Today" always has mail.
enum DemoMailbox {
    static let me = Contact(name: "Alex Martin", address: "alex.martin@icloud.com")

    static let accounts: [Account] = [
        Account(id: "personal", name: "Personal", address: "alex.martin@icloud.com", provider: .iCloud, paletteIndex: 0, monogram: "P"),
        Account(id: "lumen", name: "Lumen Studio", address: "alex@lumen.studio", provider: .gmail, paletteIndex: 1, monogram: "L"),
        Account(id: "freelance", name: "Freelance", address: "hello@alexmartin.design", provider: .fastmail, paletteIndex: 2, monogram: "F"),
        Account(id: "orbit", name: "Orbit", address: "alex@orbit-app.dev", provider: .imap, paletteIndex: 3, monogram: "O"),
    ]

    static let labels = ["Projects", "Family", "Taxes 2026"]

    // MARK: Senders

    static let harbor = Contact(name: "Harbor", address: "no-reply@harbor.example", brandSymbol: "lock.fill")
    static let maya = Contact(name: "Maya Okoye", address: "maya@lumen.studio")
    static let paperTrail = Contact(name: "Paper Trail Weekly", address: "letters@papertrail.example", brandSymbol: "newspaper.fill")
    static let keystone = Contact(name: "Keystone Bank", address: "alerts@keystone-bank.example", brandSymbol: "building.columns.fill")
    static let lucia = Contact(name: "Lucía Fernández", address: "lucia.fdez@icloud.example")
    static let northline = Contact(name: "Northline Air", address: "boarding@northline.example", brandSymbol: "airplane")
    static let tracklane = Contact(name: "Tracklane", address: "notify@tracklane.example", brandSymbol: "checklist")
    static let pixelpost = Contact(name: "Pixelpost", address: "hello@pixelpost.example", brandSymbol: "photo.on.rectangle.angled")
    static let sam = Contact(name: "Sam Chen", address: "sam@chen-partners.example")
    static let ines = Contact(name: "Inês Carvalho", address: "ines@lumen.studio")
    static let cardinal = Contact(name: "Cardinal ID", address: "verify@cardinal-id.example", brandSymbol: "person.badge.key.fill")
    static let circle = Contact(name: "Circle Events", address: "invites@circle.example", brandSymbol: "person.3.fill")
    static let clinic = Contact(name: "Riverside Clinic", address: "appointments@riverside.example", brandSymbol: "cross.case.fill")
    static let theo = Contact(name: "Théo Laurent", address: "theo.laurent@fastmail.example")
    static let parcel = Contact(name: "Parcel", address: "updates@parcel.example", brandSymbol: "shippingbox.fill")
    static let oakAsh = Contact(name: "Oak & Ash", address: "studio@oakandash.example", brandSymbol: "leaf.fill")
    static let orbitCloud = Contact(name: "Orbit Cloud", address: "security@orbit-app.dev", brandSymbol: "cloud.fill")
    static let hannah = Contact(name: "Hannah Weiss", address: "hannah@weiss-legal.example")
    static let nora = Contact(name: "Nora Lindqvist", address: "nora.l@icloud.example")
    static let prizeDesk = Contact(name: "Prize Desk", address: "winner@prize-desk.example", brandSymbol: "gift.fill")

    // MARK: Messages

    static func messages(now: Date = .now) -> [Message] {
        func ago(minutes: Double = 0, hours: Double = 0, days: Double = 0) -> Date {
            now.addingTimeInterval(-(minutes * 60 + hours * 3600 + days * 86_400))
        }
        let pdf = "com.adobe.pdf", numbers = "com.apple.iwork.numbers-sheet", jpeg = "public.jpeg"
        let docx = "org.openxmlformats.wordprocessingml.document", zip = "public.zip-archive", pkpass = "com.apple.pkpass"

        let list: [Message] = [
            Message(
                id: "harbor-code", accountID: "lumen", sender: harbor, recipients: [me],
                subject: "Your Harbor sign-in code",
                body: .text("""
                    Use **482913** to sign in to Harbor.

                    This code expires in 10 minutes. If you didn't try to sign in, you can ignore this email — your account is safe.

                    — The Harbor team
                    """),
                date: ago(minutes: 4), isUnread: true, category: .updates, tags: [.security]),
            Message(
                id: "maya-launch", accountID: "lumen", sender: maya, recipients: [me, ines],
                subject: "Q1 launch plan — review before Thursday",
                body: .text("""
                    Hi Alex,

                    I've attached the launch plan and the updated timeline. Two things I'd love your eyes on before we share it with the wider team:

                    1. **Pricing page** — the comparison table still lists the old Team tier. Can you confirm which plans we're showing at launch?
                    2. **Press kit** — Inês has new screenshots ready. We need your sign-off on the hero image by **Thursday, 4 pm**.

                    The rest is locked. If Thursday doesn't work, Friday morning is the latest we can go before the embargo.

                    Thanks!
                    Maya
                    """),
                date: ago(minutes: 38), isUnread: true, category: .primary, tags: [.needsReply], labels: ["Projects"],
                attachments: [
                    Attachment(name: "Launch Plan Q1.pdf", byteCount: 2_412_000, contentType: pdf),
                    Attachment(name: "Timeline.numbers", byteCount: 861_000, contentType: numbers),
                ],
                threadCount: 3),
            Message(
                id: "papertrail-82", accountID: "personal", sender: paperTrail, recipients: [me],
                subject: "Issue 82: The quiet interface",
                body: .html(DemoContent.newsletterHTML),
                date: ago(hours: 1.8), isUnread: false, category: .updates, tags: [.newsletter],
                hasUnsubscribe: true),
            Message(
                id: "keystone-receipt", accountID: "personal", sender: keystone, recipients: [me],
                subject: "You paid $42.80 at Juniper Café",
                body: .text("""
                    A payment of **$42.80** to Juniper Café was made with your card ending 4242 today.

                    If you don't recognise this payment, open the Keystone app and freeze your card.
                    """),
                date: ago(hours: 2.3), isUnread: true, category: .updates, tags: [.receipt],),
            Message(
                id: "lucia-dinner", accountID: "personal", sender: lucia, recipients: [me],
                subject: "¿Cena el sábado?",
                body: .text("""
                    ¡Hola Alex!

                    Estamos pensando en probar el restaurante nuevo del puerto el sábado por la noche. ¿Te apuntas? Reservamos a las 21:00 si confirmas antes del jueves.

                    Un abrazo,
                    Lucía
                    """),
                date: ago(hours: 3.1), isUnread: true, category: .primary, labels: ["Family"], language: "es"),
            Message(
                id: "northline-pass", accountID: "freelance", sender: northline, recipients: [me],
                subject: "Boarding pass · Lisbon → Amsterdam",
                body: .text("""
                    You're all set for **NL 482** on Saturday.

                    Boarding opens at 14:05 at gate B12. Seat 14A, one carry-on included. Your boarding pass is attached and works offline in Wallet.
                    """),
                date: ago(hours: 4.2), category: .updates, tags: [.travel],
                attachments: [Attachment(name: "Boarding Pass.pkpass", byteCount: 64_000, contentType: pkpass)],),
            Message(
                id: "tracklane-assign", accountID: "orbit", sender: tracklane, recipients: [me],
                subject: "3 issues were assigned to you",
                body: .text("""
                    **ORB-214** Sync stalls after waking from sleep
                    **ORB-219** Settings window loses its size
                    **ORB-221** Crash when importing a 2 GB archive

                    Open Tracklane to see the details.
                    """),
                date: ago(hours: 5.1), category: .updates),
            Message(
                id: "pixelpost-promo", accountID: "personal", sender: pixelpost, recipients: [me],
                subject: "40% off annual plans — this week only",
                body: .text("Unlimited albums, shared libraries and full-resolution backups. Upgrade before Sunday to keep the price for life."),
                date: ago(hours: 6.4), category: .promotions,
                hasUnsubscribe: true),

            Message(
                id: "sam-invoice", accountID: "freelance", sender: sam, recipients: [me],
                subject: "Invoice 2026-114 is paid",
                body: .text("Hi Alex — the transfer for invoice 2026-114 went through this morning. Thanks again for turning the brand guidelines around so quickly.\n\nSam"),
                date: ago(days: 1.1), category: .primary, tags: [.receipt], labels: ["Taxes 2026"]),
            Message(
                id: "ines-concepts", accountID: "lumen", sender: ines, recipients: [me, maya],
                subject: "Brand refresh — first concepts",
                body: .text("""
                    Hey both,

                    Three directions attached. My favourite is **B**: it keeps the wordmark but loosens the grid, which gives the product shots more room.

                    Happy to walk you through them tomorrow at 10 if that works.

                    Inês
                    """),
                date: ago(days: 1.2), isFlagged: true, category: .primary, labels: ["Projects"],
                attachments: [
                    Attachment(name: "Concept A.jpg", byteCount: 3_100_000, contentType: jpeg),
                    Attachment(name: "Concept B.jpg", byteCount: 2_900_000, contentType: jpeg),
                    Attachment(name: "Concept C.jpg", byteCount: 3_400_000, contentType: jpeg),
                ]),
            Message(
                id: "cardinal-verify", accountID: "orbit", sender: cardinal, recipients: [me],
                subject: "Verify your email address",
                body: .text("Your verification code is **K7QM2X**. Enter it in the app to finish creating your Cardinal ID. It expires in 30 minutes."),
                date: ago(days: 1.3), category: .updates, tags: [.security]),
            Message(
                id: "circle-invite", accountID: "personal", sender: circle, recipients: [me],
                subject: "Noah invited you to Design Breakfast",
                body: .text("Noah Brandt invited you to **Design Breakfast** on Friday at 8:30. 14 people are going."),
                date: ago(days: 1.5), category: .social, hasUnsubscribe: true),

            Message(
                id: "clinic-reminder", accountID: "personal", sender: clinic, recipients: [me],
                subject: "Appointment reminder — Tuesday 9:30",
                body: .text("This is a reminder of your appointment with Dr. Amara Diallo on Tuesday at 9:30. Reply C to confirm or call us to reschedule."),
                date: ago(days: 2.2), category: .updates),
            Message(
                id: "theo-keys", accountID: "freelance", sender: theo, recipients: [me],
                subject: "Re: Apartment keys",
                body: .text("I'll be home after 6 on Wednesday, so you can drop the keys then. Or leave them with the concierge if that's easier — just let me know which."),
                date: ago(days: 2.6), isUnread: true, category: .primary, tags: [.needsReply], threadCount: 4),
            Message(
                id: "parcel-delivered", accountID: "personal", sender: parcel, recipients: [me],
                subject: "Your order was delivered",
                body: .text("Order 48213 was delivered to the front desk at 11:42. A photo of the delivery is in the app."),
                date: ago(days: 3.1), category: .updates, tags: [.receipt]),
            Message(
                id: "orbit-security", accountID: "orbit", sender: orbitCloud, recipients: [me],
                subject: "New sign-in from Safari on Mac",
                body: .text("We noticed a new sign-in to your Orbit Cloud account from Safari on Mac near Lisbon. If this was you, there's nothing to do."),
                date: ago(days: 3.4), category: .updates, tags: [.security]),
            Message(
                id: "oak-collection", accountID: "personal", sender: oakAsh, recipients: [me],
                subject: "The winter collection is here",
                body: .text("Wool throws, stoneware and our first lamp. Free delivery this weekend."),
                date: ago(days: 4), category: .promotions, hasUnsubscribe: true),
            Message(
                id: "hannah-contract", accountID: "orbit", sender: hannah, recipients: [me],
                subject: "Contract draft v2",
                body: .text("Alex, here is the second draft with your comments addressed. Clause 7 (liability) is the only open point — see my note in the margin."),
                date: ago(days: 4.5), category: .primary, labels: ["Projects"],
                attachments: [Attachment(name: "Orbit Services Agreement v2.docx", byteCount: 182_000, contentType: docx)]),
            Message(
                id: "nora-photos", accountID: "personal", sender: nora, recipients: [me],
                subject: "Photos from the trip",
                body: .text("Finally sorted them! The zip has everything, the best ones are in the 'favourites' folder. Porto was a dream."),
                date: ago(days: 9), category: .primary, labels: ["Family"],
                attachments: [Attachment(name: "Porto 2026.zip", byteCount: 248_000_000, contentType: zip)]),
            Message(
                id: "keystone-statement", accountID: "personal", sender: keystone, recipients: [me],
                subject: "Your November statement is ready",
                body: .text("Your statement for November is ready to view in the Keystone app."),
                date: ago(days: 12), category: .updates, labels: ["Taxes 2026"]),

            Message(
                id: "sent-maya", accountID: "lumen", mailbox: .sent, sender: me, recipients: [maya],
                subject: "Re: Q1 launch plan", body: .text("Looks great — I'll review the pricing table tonight."),
                date: ago(days: 1)),
            Message(
                id: "sent-theo", accountID: "freelance", mailbox: .sent, sender: me, recipients: [theo],
                subject: "Apartment keys", body: .text("When are you around this week to swap keys?"),
                date: ago(days: 3)),
            Message(
                id: "draft-proposal", accountID: "freelance", mailbox: .drafts, sender: me, recipients: [sam],
                subject: "Proposal for the spring campaign",
                body: .text("Hi Sam, following our call, here is how I'd approach the spring campaign…"),
                date: ago(hours: 20)),
            Message(
                id: "archived-receipt", accountID: "personal", mailbox: .archive, sender: parcel, recipients: [me],
                subject: "Your order has shipped", body: .text("Order 47109 is on its way."), date: ago(days: 20),
                category: .updates, tags: [.receipt]),
            Message(
                id: "snoozed-dentist", accountID: "personal", mailbox: .snoozed, sender: clinic, recipients: [me],
                subject: "Time for your check-up", body: .text("It has been six months since your last visit."),
                date: ago(days: 6), category: .updates),
            Message(
                id: "junk-prize", accountID: "personal", mailbox: .junk, sender: prizeDesk, recipients: [me],
                subject: "You have been selected!!", body: .text("Claim your cruise now."), date: ago(days: 2),
                category: .promotions),
            Message(
                id: "trash-old", accountID: "orbit", mailbox: .trash, sender: tracklane, recipients: [me],
                subject: "Weekly digest", body: .text("Nothing new this week."), date: ago(days: 8),
                category: .updates),
        ]
        return list.map { $0.classified() }
    }
}
