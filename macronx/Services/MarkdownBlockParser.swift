import Foundation

nonisolated enum MarkdownBlock: Identifiable, Hashable, Sendable {
    case heading(lineNumber: Int, level: Int, text: String)
    case codeBlock(startLine: Int, language: String?, code: String)
    case blockquote(lineNumber: Int, text: String)
    case text(lineNumber: Int, text: String)
    case spacer(lineNumber: Int)

    var id: String {
        switch self {
        case .heading(let line, _, _): return "h:\(line)"
        case .codeBlock(let line, _, _): return "code:\(line)"
        case .blockquote(let line, _): return "q:\(line)"
        case .text(let line, _): return "t:\(line)"
        case .spacer(let line): return "s:\(line)"
        }
    }
}

nonisolated enum MarkdownBlockParser {
    /// Mirrors `macronx-tui/src/ui/inbox_show.rs::style_markdown`:
    /// parses headings (`#`), fenced code blocks (``` / ~~~), blockquotes (`>`),
    /// blank spacers, and plain/inline-bold text lines.
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        guard !markdown.isEmpty else { return [] }

        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [MarkdownBlock] = []
        var codeFenceStart: Int?
        var codeLanguage: String?
        var codeLines: [String] = []

        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if isCodeFence(trimmed) {
                if let start = codeFenceStart {
                    blocks.append(.codeBlock(
                        startLine: start,
                        language: codeLanguage,
                        code: codeLines.joined(separator: "\n")
                    ))
                    codeFenceStart = nil
                    codeLanguage = nil
                    codeLines = []
                } else {
                    codeFenceStart = lineNumber
                    let lang = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                    codeLanguage = lang.isEmpty ? nil : lang
                }
                continue
            }

            if codeFenceStart != nil {
                codeLines.append(rawLine)
                continue
            }

            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(lineNumber: lineNumber, level: heading.level, text: heading.text))
            } else if trimmed.hasPrefix(">") {
                let quote = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                blocks.append(.blockquote(lineNumber: lineNumber, text: quote))
            } else if trimmed.isEmpty {
                blocks.append(.spacer(lineNumber: lineNumber))
            } else {
                blocks.append(.text(lineNumber: lineNumber, text: rawLine))
            }
        }

        // Flush any unclosed fenced code block gracefully
        if let start = codeFenceStart {
            blocks.append(.codeBlock(
                startLine: start,
                language: codeLanguage,
                code: codeLines.joined(separator: "\n")
            ))
        }

        return blocks
    }

    private static func isCodeFence(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard hashes > 0 else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return (min(hashes, 6), text)
    }
}
