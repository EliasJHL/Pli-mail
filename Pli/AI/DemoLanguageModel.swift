import AppKit
import Foundation

/// Canned answers streamed word by word, so the interface can be reviewed before any model exists.
/// It answers only what it has demo content for; everything else is reported as unavailable.
struct DemoLanguageModel: LanguageModelBackend {
    let descriptor = BackendDescriptor(name: String(localized: "Demo responses"), isSimulated: true, runsOnDevice: true)

    func respond(to task: AITask) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let producer = Task {
                try? await Task.sleep(for: .milliseconds(450))  // the pause a real first token would take
                let text: String
                do { text = try answer(for: task) } catch {
                    continuation.finish(throwing: error)
                    return
                }
                var buffer = ""
                for word in text.split(separator: " ", omittingEmptySubsequences: false) {
                    if Task.isCancelled {
                        continuation.finish(throwing: CancellationError())
                        return
                    }
                    buffer += (buffer.isEmpty ? "" : " ") + word
                    continuation.yield(buffer)
                    try? await Task.sleep(for: .milliseconds(22))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in producer.cancel() }
        }
    }

    private func answer(for task: AITask) throws -> String {
        let isDemoDraft = { (text: String) in text == DemoContent.draftWithTypos || text == DemoContent.proofread }
        let noModel = String(localized: "This needs the local model, which isn't installed yet.")
        switch task {
        case .summarize(let message):
            guard let summary = DemoContent.summaries[message.id] else { throw AIUnavailable(reason: noModel) }
            return ([summary.gist] + summary.points.map { "• \($0)" }).joined(separator: "\n")
        case .proofread(let text):
            return text == DemoContent.draftWithTypos ? DemoContent.proofread : Self.spellChecked(text)
        case .rewrite(let text, let tone):
            guard isDemoDraft(text), let result = DemoContent.rewrites[tone?.rawValue ?? "clarity"] else {
                throw AIUnavailable(reason: noModel)
            }
            return result
        case .shorten(let text):
            guard isDemoDraft(text), let result = DemoContent.rewrites["shorten"] else { throw AIUnavailable(reason: noModel) }
            return result
        case .expand(let text):
            guard isDemoDraft(text), let result = DemoContent.rewrites["expand"] else { throw AIUnavailable(reason: noModel) }
            return result
        case .translate(let text, let language):
            guard isDemoDraft(text), let result = DemoContent.rewrites[language] else { throw AIUnavailable(reason: noModel) }
            return result
        case .translateMessage(let message, _):
            guard let translation = DemoContent.translations[message.id] else { throw AIUnavailable(reason: noModel) }
            return translation.text
        case .suggestReplies(let message):
            return (DemoContent.replySuggestions[message.id] ?? []).joined(separator: "\n")
        case .draftReply(let message):
            guard let draft = DemoContent.draftReplies[message.id] else { throw AIUnavailable(reason: noModel) }
            return draft
        case .actionItems(let message):
            guard let summary = DemoContent.summaries[message.id] else { throw AIUnavailable(reason: noModel) }
            let items = summary.points.map { "• \($0)" }.joined(separator: "\n")
            let dates = summary.dates.isEmpty ? "• None stated" : summary.dates.map { "• \($0)" }.joined(separator: "\n")
            return "**Action items**\n\(items)\n\n**Deadlines**\n\(dates)"
        case .importantMessages:
            return DemoContent.importantToday
        case .ask(let question, _):
            guard let answer = DemoContent.assistantAnswer(to: question) else { throw AIUnavailable(reason: noModel) }
            return answer
        }
    }

    /// Outside the scripted draft, the system spell checker gives a truthful, if modest, correction.
    private static func spellChecked(_ text: String) -> String {
        let checker = NSSpellChecker.shared
        var result = text as NSString
        var location = 0
        while location < result.length {
            let range = checker.checkSpelling(of: result as String, startingAt: location)
            guard range.location != NSNotFound, range.location >= location else { break }
            let word = result.substring(with: range)
            if let fix = checker.correction(
                forWordRange: range, in: result as String, language: checker.language(), inSpellDocumentWithTag: 0)
            {
                result = result.replacingCharacters(in: range, with: fix) as NSString
                location = range.location + (fix as NSString).length
            } else {
                location = range.location + (word as NSString).length
            }
        }
        return result as String
    }
}
