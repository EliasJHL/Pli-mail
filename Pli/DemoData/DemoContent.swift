import Foundation

/// Simulated AI output and rich content for the visual phase.
/// Shown only behind a "Demo" badge; nothing here comes from a model.
enum DemoContent {
    struct Summary: Equatable {
        var gist: String
        var points: [String]
        var dates: [String]
    }

    static let summaries: [String: Summary] = [
        "maya-launch": Summary(
            gist: "Maya needs two decisions from you before the Q1 launch plan is shared.",
            points: [
                "Confirm which plans the pricing table shows at launch.",
                "Approve Inês's new hero image for the press kit.",
                "Everything else in the plan is final.",
            ],
            dates: ["Thursday, 4 pm — sign-off", "Friday morning — latest fallback"]),
        "papertrail-82": Summary(
            gist: "This issue argues that the best interfaces stay quiet until you need them.",
            points: [
                "Let the content lead: chrome should recede while you read.",
                "Keyboard-first tools earn trust faster than tours.",
                "Quiet defaults beat dozens of settings.",
            ],
            dates: []),
        "ines-concepts": Summary(
            gist: "Inês shares three brand directions and recommends B.",
            points: ["B keeps the wordmark and loosens the grid.", "She offers a walkthrough tomorrow at 10."],
            dates: ["Tomorrow, 10:00 — walkthrough"]),
        "theo-keys": Summary(
            gist: "Théo asks how you'd like to return the apartment keys.",
            points: ["He's home after 6 pm on Wednesday.", "Alternatively, leave them with the concierge."],
            dates: ["Wednesday, after 6 pm"]),
        "hannah-contract": Summary(
            gist: "Hannah sent contract draft v2 with your comments addressed.",
            points: ["Only clause 7 (liability) is still open."],
            dates: []),
    ]

    static let replySuggestions: [String: [String]] = [
        "maya-launch": [
            "Thursday works — I'll send the pricing decision by noon.",
            "Can we move the sign-off to Friday morning?",
            "Approved. Let's ship with the three current plans.",
        ],
        "lucia-dinner": [
            "¡Me apunto! Reservad para cuatro.",
            "El sábado no puedo, ¿qué tal el domingo?",
        ],
        "theo-keys": [
            "Wednesday after 6 is perfect, see you then.",
            "I'll leave them with the concierge on Tuesday.",
        ],
        "ines-concepts": [
            "B is my favourite too — 10 tomorrow works.",
            "Can we push the walkthrough to the afternoon?",
        ],
    ]

    /// Translations into the reader's language, keyed by message.
    static let translations: [String: (language: String, text: String)] = [
        "lucia-dinner": (
            "English",
            """
            Hi Alex!

            We're thinking of trying the new restaurant by the harbour on Saturday night. Are you in? We'll book for 9 pm if you confirm before Thursday.

            Hugs,
            Lucía
            """
        ),
        "maya-launch": (
            "Français",
            """
            Bonjour Alex,

            J'ai joint le plan de lancement et le calendrier mis à jour. Deux points à valider avant de le partager à toute l'équipe :

            1. **Page tarifs** : le tableau comparatif affiche encore l'ancienne offre Team. Peux-tu confirmer les offres présentées au lancement ?
            2. **Dossier de presse** : Inês a de nouvelles captures. Il nous faut ton accord sur l'image principale d'ici **jeudi, 16 h**.

            Le reste est figé. Si jeudi ne convient pas, vendredi matin est la limite avant l'embargo.

            Merci !
            Maya
            """
        ),
    ]


    /// Canned answers for questions typed in the demo; `nil` means "needs the real model".
    static func assistantAnswer(to prompt: String) -> String? {
        let p = prompt.lowercased()
        if p.contains("reply") || p.contains("answer") {
            return """
                Two conversations are waiting on you:

                • **Maya Okoye** — Q1 launch plan. She needs the pricing decision and the hero image sign-off by Thursday, 4 pm.
                • **Théo Laurent** — Apartment keys. He's home after 6 on Wednesday.
                """
        }
        if p.contains("today") || p.contains("catch me up") { return importantToday }
        if p.contains("deadline") || p.contains("due") {
            return """
                • **Thursday, 4 pm** — hero image sign-off for Maya.
                • **Thursday** — confirm dinner with Lucía.
                • **Saturday, 14:05** — boarding for NL 482 to Amsterdam.
                """
        }
        if p.contains("attachment") {
            return "Maya sent **2 attachments** today: *Launch Plan Q1.pdf* (2.4 MB) and *Timeline.numbers* (861 KB)."
        }
        return nil
    }

    // MARK: Composer

    static let draftWithTypos = """
        Hi Maya,

        Thanks for sending the plan. I think the timline works, but we should definitly move the review to thursday so the team has time to adress the feedback from Inês.

        I'll confirm the pricing tiers by tomorow.

        Best,
        Alex
        """

    static let proofread = """
        Hi Maya,

        Thanks for sending the plan. I think the timeline works, but we should definitely move the review to Thursday so the team has time to address the feedback from Inês.

        I'll confirm the pricing tiers by tomorrow.

        Best,
        Alex
        """

    static let rewrites: [String: String] = [
        "friendly": """
            Hi Maya,

            Thanks so much for the plan — it's looking great! The timeline works for me. Could we nudge the review to Thursday? That way everyone has a bit more room to work through Inês's feedback.

            I'll get back to you on the pricing tiers by tomorrow.

            Cheers,
            Alex
            """,
        "professional": """
            Hi Maya,

            Thank you for sharing the plan. The timeline works; however, I suggest moving the review to Thursday to give the team time to address Inês's feedback.

            I will confirm the pricing tiers by tomorrow.

            Best regards,
            Alex
            """,
        "confident": """
            Hi Maya,

            The plan is solid and the timeline works. Let's move the review to Thursday so the team can fully address Inês's feedback.

            You'll have the pricing tiers from me by tomorrow.

            Best,
            Alex
            """,
        "clarity": """
            Hi Maya,

            Thanks for the plan. The timeline works for me, with one change: let's hold the review on Thursday so the team has time to address Inês's feedback.

            I'll confirm the pricing tiers by tomorrow.

            Best,
            Alex
            """,
        "shorten": """
            Hi Maya,

            Timeline works. Let's move the review to Thursday so the team can address Inês's feedback. Pricing tiers by tomorrow.

            Alex
            """,
        "expand": """
            Hi Maya,

            Thanks for sending the plan — it's clear and well organised. The timeline works for me, but I'd suggest moving the review to Thursday. That gives the team two full days to address Inês's feedback on the hero image and the press kit, rather than rushing it.

            On pricing: I'll confirm which tiers we show at launch by tomorrow, so the comparison table can be updated before the review.

            Best,
            Alex
            """,
        "Français": """
            Bonjour Maya,

            Merci pour le plan. Le calendrier me convient, mais nous devrions déplacer la revue à jeudi pour que l'équipe ait le temps de traiter les retours d'Inês.

            Je confirmerai les offres tarifaires d'ici demain.

            Bien à toi,
            Alex
            """,
    ]

    static let draftReplies: [String: String] = [
        "maya-launch": """
            Hi Maya,

            Thanks — this looks great. I'll send the pricing decision by Thursday noon, and I'm happy to sign off on Inês's hero image once I've seen the final crop.

            Best,
            Alex
            """,
        "theo-keys": """
            Hi Théo,

            Wednesday after 6 works for me — I'll bring the keys by then.

            Thanks,
            Alex
            """,
        "lucia-dinner": """
            ¡Hola Lucía!

            ¡Me apunto! Reservad para cuatro el sábado a las 21:00.

            Un abrazo,
            Alex
            """,
    ]

    static let importantToday = """
        Three messages need you today:

        • **Maya Okoye** — Q1 launch plan. Pricing decision and hero image sign-off due Thursday, 4 pm.
        • **Harbor** — a sign-in code arrived a few minutes ago; it expires in 10 minutes.
        • **Lucía Fernández** — dinner on Saturday; she needs an answer before Thursday.

        Everything else is receipts, updates and a newsletter.
        """

    static let trackerHelp = "Hidden images that report when and where you open a message. Pli blocks remote content before it loads."

    // MARK: HTML

    static let newsletterHTML = """
        <!doctype html>
        <html><head><meta charset="utf-8">
        <style>
          body { margin: 0; background: #ffffff; color: #1d1d1f; font: 15px/1.6 -apple-system, system-ui, sans-serif; }
          .wrap { max-width: 600px; margin: 0 auto; padding: 28px 28px 36px; }
          .mast { display: flex; justify-content: space-between; align-items: baseline; border-bottom: 1px solid #e6e6e6; padding-bottom: 14px; }
          .brand { font: 600 12px/1 -apple-system, sans-serif; letter-spacing: 0.18em; text-transform: uppercase; color: #8a5a2b; }
          .issue { font-size: 12px; color: #8e8e93; }
          .hero { background: #f4ede3; border-radius: 10px; padding: 30px 28px; margin: 22px 0 26px; }
          .kicker { font: 600 11px/1 -apple-system, sans-serif; letter-spacing: 0.14em; text-transform: uppercase; color: #8a5a2b; }
          h1 { font: 700 34px/1.1 "New York", Georgia, serif; margin: 10px 0 10px; letter-spacing: -0.01em; }
          .dek { font-size: 17px; color: #4a4a4f; margin: 0; }
          h2 { font: 600 20px/1.3 "New York", Georgia, serif; margin: 28px 0 6px; }
          p { margin: 0 0 14px; }
          .foot { margin-top: 30px; padding-top: 14px; border-top: 1px solid #e6e6e6; font-size: 12px; color: #8e8e93; }
          a { color: #8a5a2b; }
          img.px { width: 1px; height: 1px; }
        </style></head>
        <body><div class="wrap">
          <div class="mast"><span class="brand">Paper Trail</span><span class="issue">Issue 82 · Weekly</span></div>
          <div class="hero">
            <div class="kicker">This week</div>
            <h1>The quiet interface</h1>
            <p class="dek">Why the tools we keep are the ones that wait to be asked.</p>
          </div>
          <p>Good morning. This week is about restraint — the interfaces we return to are the ones that leave room for the work itself.</p>
          <h2>1. Let the content lead</h2>
          <p>When a screen opens on the thing you came for, everything else should step back. Chrome that recedes while you read is not minimalism; it's respect.</p>
          <h2>2. Teach with the keyboard</h2>
          <p>A shortcut shown in the right place, once, earns more trust than a ten-step tour.</p>
          <h2>3. Prefer quiet defaults</h2>
          <p>Every setting is a question you ask the reader. Ask fewer, and make the answer you chose for them the one they would have picked.</p>
          <h2>4. Show state, not chrome</h2>
          <p>A badge that says something true — unread, waiting, expired — earns its pixels. A border that only separates rarely does. Before you add a line, ask what it tells the reader that the spacing could not.</p>
          <h2>5. Let motion explain</h2>
          <p>Animation is a sentence, not punctuation. When a panel grows out of the button that opened it, the reader learns where it came from and where it will go. When everything bounces, nothing does.</p>
          <h2>From the inbox</h2>
          <p>Last week we asked what tool you would not give up. The most common answer was a plain text editor with one good shortcut. The second was a paper notebook. We are taking the hint.</p>
          <p>See you next week,<br>The Paper Trail team</p>
          <p class="foot">You're reading Paper Trail because you subscribed at papertrail.example. <a href="https://papertrail.example/unsubscribe">Unsubscribe</a></p>
          <img class="px" src="https://open.papertrail.example/p.gif" alt="">
          <img class="px" src="https://t.mailmetrics.example/o/82" alt="">
        </div></body></html>
        """
}
