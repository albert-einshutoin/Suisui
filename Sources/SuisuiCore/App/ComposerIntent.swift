import Foundation

/// What the shared field does when Return is pressed.
///
/// The guess only chooses which of the two visible buttons is highlighted.
/// Both stay one press away, so a wrong guess costs nothing and the rule can be
/// a short, predictable list instead of a model call on every keystroke.
public enum ComposerIntent: Equatable, Sendable {
    /// Write it down as it is. Stays on this Mac.
    case add
    /// Hand it to Suisui as a question or a request.
    case ask

    public static func suggested(for input: String) -> ComposerIntent {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .add }
        if text.hasSuffix("?") || text.hasSuffix("？") { return .ask }

        let sentence = text.trimmingCharacters(in: trailingMarks)
        if japaneseEndings.contains(where: sentence.hasSuffix) { return .ask }

        let words = sentence.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let asks = englishOpenings.contains { words == $0 || words.hasPrefix($0 + " ") }
        return asks ? .ask : .add
    }

    private static let trailingMarks = CharacterSet(charactersIn: "。．.!！… 　")

    /// Japanese puts the request at the end of the sentence. Plain notes end in
    /// a noun or a dictionary form, so these endings do not appear in them.
    /// 「買って」 alone is left out: people write errands that way.
    private static let japaneseEndings = [
        "ですか", "ますか", "でしょうか", "だっけ",
        "教えて", "おしえて", "見せて", "まとめて", "並べて", "探して", "調べて", "考えて",
        "立てて", "組んで", "入れて", "入れといて", "決めて", "ずらして", "動かして", "作って", "手伝って",
        "ください", "下さい", "ほしい", "欲しい", "お願い", "お願いします", "頼む",
    ]

    /// Most English tasks start with a verb too ("Plan the launch"), so only
    /// openings that address someone else count as a request.
    private static let englishOpenings = [
        "what", "what's", "when", "where", "who", "why", "which", "how",
        "show me", "tell me", "give me", "remind me", "help me",
        "can you", "could you", "would you", "will you", "please",
        "do i", "am i", "is there", "are there",
    ]
}
