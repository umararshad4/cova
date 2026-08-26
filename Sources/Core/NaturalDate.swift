import Foundation

/// Pulls a date out of a plain sentence, and gives back the sentence without it.
///
/// `NSDataDetector` does the hard part — it is the same detector that underlines dates in Mail, so
/// it already speaks every locale the system does. The job here is the unglamorous half: taking the
/// matched range back out of the string so "Lunch with Sam tomorrow at 1pm" becomes the title
/// "Lunch with Sam" rather than repeating the date back at the user.
enum NaturalDate {
    struct Result: Equatable {
        var title: String
        var date: Date?
        /// True when the phrase named a time, not just a day. A date with no time becomes an
        /// all-day event rather than one that starts at midnight.
        var hasTime: Bool
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    static func parse(_ phrase: String, relativeTo reference: Date = Date()) -> Result {
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Result(title: "", date: nil, hasTime: false) }

        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        guard let match = detector?.matches(in: trimmed, range: range).last,
              let matched = Range(match.range, in: trimmed)
        else {
            return Result(title: trimmed, date: nil, hasTime: false)
        }

        var title = trimmed
        title.removeSubrange(matched)
        title = cleaned(title)

        // A phrase that is *only* a date has no title; keep the original rather than creating an
        // untitled event, which is useless in a list.
        let resolved = title.isEmpty ? trimmed : title
        let date = match.date
        return Result(title: resolved, date: date, hasTime: hasTime(match, in: trimmed, at: matched))
    }

    /// Trailing prepositions are left behind by the removal — "Lunch with Sam on" reads badly.
    private static func cleaned(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let danglers = ["on", "at", "by", "in", "for", "this", "next", "the", "-", "–", ","]
        var changed = true
        while changed {
            changed = false
            for word in danglers {
                let suffix = " " + word
                if result.lowercased().hasSuffix(suffix) {
                    result.removeLast(suffix.count)
                    result = result.trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
                if result.lowercased() == word {
                    result = ""
                    changed = true
                }
            }
            if result.hasSuffix(",") || result.hasSuffix("-") {
                result.removeLast()
                result = result.trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
        }
        return result
    }

    /// `NSDataDetector` reports a time whether or not one was written, so infer it from the text:
    /// a digit-and-colon or an am/pm marker inside the matched range means a real time.
    private static func hasTime(
        _ match: NSTextCheckingResult, in text: String, at range: Range<String.Index>
    ) -> Bool {
        let fragment = text[range].lowercased()
        if fragment.contains(":") { return true }
        if fragment.contains("am") || fragment.contains("pm") { return true }
        if fragment.contains("noon") || fragment.contains("midnight") { return true }
        return fragment.range(of: #"\d+\s*(o'clock)"#, options: .regularExpression) != nil
    }
}
