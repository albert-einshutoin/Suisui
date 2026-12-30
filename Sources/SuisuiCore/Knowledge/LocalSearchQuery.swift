import Foundation

/// Pure search terms and candidate budgets shared by task, knowledge and repository lookups.
/// Each store retains its own ordering, pagination and record-level match checks.
enum LocalSearchQuery {
    static let maximumUnicodePrefixCandidates = 128
    static let unicodeLiteralCandidatePageSize = 128
    static let maximumUnicodeLiteralCandidates = 1_024

    static func needsUnicodeLiteralPaging(for tokens: [String]) -> Bool {
        tokens.contains { token in
            guard token.unicodeScalars.contains(where: { $0.value > 0x7F }) else {
                return false
            }
            // Trigrams compare scalar sequences, so NFC/NFD equivalents need
            // the same bounded keyset path as literals below three scalars.
            return token.unicodeScalars.count < 3
                || Array(token.precomposedStringWithCanonicalMapping.unicodeScalars)
                    != Array(token.decomposedStringWithCanonicalMapping.unicodeScalars)
        }
    }

    static func unicodePrefixMatch(for tokens: [String]) -> String? {
        let prefixes = tokens.compactMap { token -> String? in
            let leadingWord = token.drop(while: { !$0.isLetter && !$0.isNumber })
            let prefix = String(leadingWord.prefix(while: { $0.isLetter || $0.isNumber }))
            guard !prefix.isEmpty,
                  prefix.unicodeScalars.contains(where: { $0.value > 0x7F }) else {
                return nil
            }
            return "\"\(escapeFTS(prefix))\"*"
        }
        guard !prefixes.isEmpty else {
            return nil
        }
        return prefixes.joined(separator: " OR ")
    }

    static func unicodeTrigramMatch(for tokens: [String]) -> String? {
        let terms = tokens.compactMap { token -> String? in
            guard token.unicodeScalars.count >= 3,
                  token.unicodeScalars.contains(where: { $0.value > 0x7F }) else {
                return nil
            }
            // The quoted phrase keeps punctuation literal, while source
            // revalidation prevents FTS tokenization from widening a match.
            return "\"\(escapeFTS(token))\""
        }
        guard !terms.isEmpty else {
            return nil
        }
        return terms.joined(separator: " OR ")
    }

    static func boundedSearchTokens(_ tokens: [String]) -> [String] {
        let maximumTokenCount = 32
        let maximumTokenLength = 128
        let half = maximumTokenCount / 2
        var prefixTokens: [String] = []
        var suffixTokens: [String] = []
        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                continue
            }
            let bounded = String(trimmed.prefix(maximumTokenLength))
            if prefixTokens.count < half {
                guard !prefixTokens.contains(bounded) else {
                    continue
                }
                prefixTokens.append(bounded)
                continue
            }
            guard !prefixTokens.contains(bounded), !suffixTokens.contains(bounded) else {
                continue
            }
            if suffixTokens.count == half {
                suffixTokens.removeFirst()
            }
            suffixTokens.append(bounded)
        }
        // Natural-language questions often place their subject at either end.
        // Keep a stable half from each side without widening SQLite bind sets.
        return prefixTokens + suffixTokens
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF,
                 0x3400...0x4DBF,
                 0x4E00...0x9FFF,
                 0xF900...0xFAFF,
                 0xFF66...0xFF9D:
                return true
            default:
                return false
            }
        }
    }

    static func escapeFTS(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "\"\"")
    }
}
