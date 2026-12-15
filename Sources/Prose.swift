import Foundation
import NaturalLanguage

enum Prose {
    // A second guard at the speech boundary, including for Skydive's direct submission.
    static func clean(_ source: String) -> String {
        var text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = text.uppercased()
        guard !["[STATUS]", "[COMPLETE]", "[INTERNAL]", "<SYSTEM", "<DEVELOPER", "<TOOL", "<REALTIME",
                "::", "<ENVIRONMENT_CONTEXT", "<INSTRUCTIONS", "<|"].contains(where: upper.hasPrefix) else { return "" }
        func replace(_ pattern: String, _ value: String = " ") {
            text = text.replacingOccurrences(of: pattern, with: value, options: .regularExpression)
        }
        replace(#"(?ms)^[ \t]*(\x60{3,}|~{3,})[^\n]*\n.*?(?:^[ \t]*\1[ \t]*$|\z)"#)
        replace(#"(?m)^\s*(?:::[\w-]+|(?:\[STATUS\]|\[COMPLETE\])|\[[^\]]+\]:\s*https?://).*$"#)
        replace(#"(?m)^[ \t]*(?:#{1,6}|>+|[-*+•]\s*(?:\[[xX ]\])?|\d{1,3}[.)])\s+"#,"")
        replace(#"(?m)^\s*[-*_=|: ]{3,}$"#)
        replace(#"!\[[^\]]*\]\((?:[^()\n]|\([^()\n]*\))*\)"#)
        replace(#"\[([^\]\n]+)\](?:\((?:[^()\n]|\([^()\n]*\))*\)|\[[^\]]*\])"#, "$1")
        replace(#"(?i)(?:\b[a-z][a-z0-9+.-]{1,20}://|\bwww\.|mailto:)\S+"#)
        replace(#"(?i)\b(?:[\w-]+\.)+(?:com|net|org|app|io|dev|ai|edu|gov|co|me|info|xyz|us|uk)\b[^\s,;]*"#)
        replace(#"(?<!\w)(?:~?/|[a-zA-Z]:\\)[^\s)\]]+(?:[/\\][^\s)\]]*)+"#)
        replace(#"【[^】]*】|[^]*|<[^>\n]+>|\[\d+\]"#)
        replace(#"[\x60*_~]+|\\(?=[()\[\]#>])"#, "")
        replace(#"\s*\|\s*"#, ", ")
        replace(#"[\[\]{}]|[\x00-\x08\x0B\x0C\x0E-\x1F]"#)
        replace(#"&amp;| & "#, " and ")
        replace(#"[ \t]+"#)
        replace(#" +([.,?!:;])"#, "$1")
        replace(#"(?m)^[\s,.:;-]+$"#)
        replace(#"(?m)([\p{L}\p{N}]) *\r?\n+"#, "$1. ")
        replace(#"\s+"#)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.rangeOfCharacter(from: .alphanumerics) == nil ? "" : text
    }

    // Keep the first buffer short, and bound every chunk well below Kokoro's token limit.
    static func chunks(_ text: String) -> [String] {
        let text = text
            .replacingOccurrences(of: #"(?i)\bChatGPT\b"#, with: "Chat G P T", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bSkydive\b"#, with: "Sky dive", options: .regularExpression)
            .replacingOccurrences(of: #"\bAI\b"#, with: "A I", options: .regularExpression)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var parts = [String]()
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            var rest = text[range]
            while !rest.isEmpty {
                let limit = parts.isEmpty ? 104 : 195
                let prefix = rest.prefix(limit)
                var end = prefix.endIndex
                if end != rest.endIndex, let cut = prefix.lastIndex(where: { $0.isWhitespace }) {
                    end = rest.index(after: cut)
                }
                let piece = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                if piece.rangeOfCharacter(from: .alphanumerics) != nil { parts.append(piece) }
                rest = rest[end...]
            }
            return true
        }
        return parts
    }
}

struct RecentReplies {
    private var last: [String:Date] = [:]
    mutating func accept(_ text: String, at now: Date = Date()) -> Bool {
        last = last.filter { now.timeIntervalSince($0.value) < 60 }
        let key = text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        guard !key.isEmpty, last[key] == nil else { return false }
        last[key] = now
        return true
    }
}
