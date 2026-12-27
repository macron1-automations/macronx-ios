import Foundation

nonisolated enum MarkdownTableAlignment: Hashable, Sendable {
    case leading
    case center
    case trailing
}

nonisolated enum MarkdownListMarker: Hashable, Sendable {
    case bullet
    case ordered(Int)
}

nonisolated enum MarkdownBlock: Identifiable, Hashable, Sendable {
    case heading(lineNumber: Int, level: Int, text: String)
    case codeBlock(startLine: Int, language: String?, code: String)
    case blockquote(lineNumber: Int, text: String)
    case listItem(lineNumber: Int, indentLevel: Int, marker: MarkdownListMarker, text: String)
    case divider(lineNumber: Int)
    case table(startLine: Int, headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case text(lineNumber: Int, text: String)
    case spacer(lineNumber: Int)

    var id: String {
        switch self {
        case .heading(let line, _, _): return "h:\(line)"
        case .codeBlock(let line, _, _): return "code:\(line)"
        case .blockquote(let line, _): return "q:\(line)"
        case .listItem(let line, _, _, _): return "li:\(line)"
        case .divider(let line): return "d:\(line)"
        case .table(let line, _, _, _): return "tbl:\(line)"
        case .text(let line, _): return "t:\(line)"
        case .spacer(let line): return "s:\(line)"
        }
    }
}

nonisolated enum MarkdownBlockParser {
    /// Mirrors `macronx-tui/src/ui/inbox_show.rs::style_markdown` and extends it with
    /// thematic dividers (`---`, `***`, `___`), ordered/unordered lists, and GFM tables.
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

        var index = 0
        while index < lines.count {
            let rawLine = lines[index]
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
                index += 1
                continue
            }

            if codeFenceStart != nil {
                codeLines.append(rawLine)
                index += 1
                continue
            }

            if isDivider(trimmed) {
                blocks.append(.divider(lineNumber: lineNumber))
                index += 1
            } else if let tableResult = tryParseTable(lines: lines, from: index) {
                blocks.append(tableResult.block)
                index = tableResult.nextIndex
            } else if let heading = parseHeading(trimmed) {
                blocks.append(.heading(lineNumber: lineNumber, level: heading.level, text: heading.text))
                index += 1
            } else if let item = parseListItem(rawLine) {
                blocks.append(.listItem(
                    lineNumber: lineNumber,
                    indentLevel: item.indentLevel,
                    marker: item.marker,
                    text: item.text
                ))
                index += 1
            } else if trimmed.hasPrefix(">") {
                let quote = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                blocks.append(.blockquote(lineNumber: lineNumber, text: quote))
                index += 1
            } else if trimmed.isEmpty {
                blocks.append(.spacer(lineNumber: lineNumber))
                index += 1
            } else {
                blocks.append(.text(lineNumber: lineNumber, text: rawLine))
                index += 1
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

    private static func isDivider(_ trimmed: String) -> Bool {
        guard !trimmed.isEmpty else { return false }
        var marker: Character?
        var count = 0

        for ch in trimmed {
            if ch == " " || ch == "\t" {
                continue
            }
            guard ch == "-" || ch == "*" || ch == "_" else {
                return false
            }
            if let existing = marker, existing != ch {
                return false
            }
            marker = ch
            count += 1
        }

        return count >= 3
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard hashes > 0 else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return (min(hashes, 6), text)
    }

    private static func parseListItem(_ rawLine: String) -> (indentLevel: Int, marker: MarkdownListMarker, text: String)? {
        var leadingSpaces = 0
        var idx = rawLine.startIndex

        while idx < rawLine.endIndex {
            let ch = rawLine[idx]
            if ch == " " {
                leadingSpaces += 1
            } else if ch == "\t" {
                leadingSpaces += 2
            } else {
                break
            }
            idx = rawLine.index(after: idx)
        }

        guard idx < rawLine.endIndex else { return nil }
        let rest = rawLine[idx...]
        guard let first = rest.first else { return nil }
        let indentLevel = leadingSpaces / 2

        // Unordered list: `- `, `* `, or `+ ` (space required so `*italic*` / `**bold**` stay text)
        if first == "-" || first == "*" || first == "+" {
            let afterMarker = rest.dropFirst()
            guard let space = afterMarker.first, space == " " || space == "\t" else {
                return nil
            }
            let text = afterMarker.trimmingCharacters(in: .whitespaces)
            return (indentLevel, .bullet, text)
        }

        // Ordered list: `1. ` or `1) ` (space required so numbers like `3.14` stay text)
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty, digits.count <= 9, let number = Int(digits) else {
            return nil
        }
        let afterDigits = rest.dropFirst(digits.count)
        guard let delimiter = afterDigits.first, delimiter == "." || delimiter == ")" else {
            return nil
        }
        let afterDelimiter = afterDigits.dropFirst()
        guard let space = afterDelimiter.first, space == " " || space == "\t" else {
            return nil
        }
        let text = afterDelimiter.trimmingCharacters(in: .whitespaces)
        return (indentLevel, .ordered(number), text)
    }

    private static func tryParseTable(
        lines: [String],
        from startIndex: Int
    ) -> (block: MarkdownBlock, nextIndex: Int)? {
        guard startIndex + 1 < lines.count else { return nil }

        let headerTrimmed = lines[startIndex].trimmingCharacters(in: .whitespaces)
        let separatorTrimmed = lines[startIndex + 1].trimmingCharacters(in: .whitespaces)

        guard !headerTrimmed.isEmpty,
              !separatorTrimmed.isEmpty,
              !isCodeFence(headerTrimmed),
              !isCodeFence(separatorTrimmed),
              headerTrimmed.contains("|"),
              separatorTrimmed.contains("|") else {
            return nil
        }

        let headers = splitTableRow(headerTrimmed)
        let separatorCells = splitTableRow(separatorTrimmed)
        guard !headers.isEmpty, separatorCells.count == headers.count else {
            return nil
        }

        var alignments: [MarkdownTableAlignment] = []
        alignments.reserveCapacity(separatorCells.count)
        for cell in separatorCells {
            guard let alignment = parseTableAlignment(cell) else {
                return nil
            }
            alignments.append(alignment)
        }

        var rows: [[String]] = []
        var nextIndex = startIndex + 2

        while nextIndex < lines.count {
            let trimmed = lines[nextIndex].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isCodeFence(trimmed) || !trimmed.contains("|") {
                break
            }

            var cells = splitTableRow(trimmed)
            if cells.count < headers.count {
                cells.append(contentsOf: repeatElement("", count: headers.count - cells.count))
            } else if cells.count > headers.count {
                cells = Array(cells.prefix(headers.count))
            }
            rows.append(cells)
            nextIndex += 1
        }

        let block = MarkdownBlock.table(
            startLine: startIndex + 1,
            headers: headers,
            alignments: alignments,
            rows: rows
        )
        return (block, nextIndex)
    }

    private static func parseTableAlignment(_ cell: String) -> MarkdownTableAlignment? {
        let trimmed = cell.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        let hasLeadingColon = trimmed.hasPrefix(":")
        let hasTrailingColon = trimmed.hasSuffix(":")

        var core = Substring(trimmed)
        if hasLeadingColon {
            core = core.dropFirst()
        }
        if hasTrailingColon && !core.isEmpty {
            core = core.dropLast()
        }

        guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else {
            return nil
        }

        if hasLeadingColon && hasTrailingColon {
            return .center
        } else if hasTrailingColon {
            return .trailing
        } else {
            return .leading
        }
    }

    /// Splits a pipe-delimited Markdown table row while preserving escaped pipes (`\|`)
    /// and pipes inside inline backtick code spans.
    private static func splitTableRow(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var cells: [String] = []
        var current = ""
        var activeFenceCount = 0
        var isEscaped = false
        var lastCharWasUnescapedPipe = false

        let chars = Array(trimmed)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            lastCharWasUnescapedPipe = false

            if isEscaped {
                if ch == "|" {
                    current.append("|")
                } else {
                    current.append("\\")
                    current.append(ch)
                }
                isEscaped = false
                i += 1
                continue
            }

            if ch == "\\" && activeFenceCount == 0 {
                isEscaped = true
                i += 1
                continue
            }

            if ch == "`" {
                var backtickCount = 1
                while i + backtickCount < chars.count && chars[i + backtickCount] == "`" {
                    backtickCount += 1
                }
                if activeFenceCount == 0 {
                    activeFenceCount = backtickCount
                } else if backtickCount == activeFenceCount {
                    activeFenceCount = 0
                }
                current.append(contentsOf: repeatElement("`", count: backtickCount))
                i += backtickCount
                continue
            }

            if ch == "|" && activeFenceCount == 0 {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                lastCharWasUnescapedPipe = true
                i += 1
                continue
            }

            current.append(ch)
            i += 1
        }

        if isEscaped {
            current.append("\\")
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))

        if trimmed.hasPrefix("|"), cells.first == "" {
            cells.removeFirst()
        }
        if lastCharWasUnescapedPipe, cells.last == "" {
            cells.removeLast()
        }

        return cells
    }
}
