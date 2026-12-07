import AppKit
import Foundation

public struct ScriptCue: Identifiable, Equatable, Sendable {
    public let id: Int
    public let title: String
    public let level: Int
    public let characterLocation: Int
    public let sourceLine: Int

    public init(id: Int, title: String, level: Int, characterLocation: Int, sourceLine: Int) {
        self.id = id
        self.title = title
        self.level = level
        self.characterLocation = characterLocation
        self.sourceLine = sourceLine
    }
}

public struct ScriptMetrics: Equatable, Sendable {
    public let cjkCharacters: Int
    public let latinWords: Int
    public let effectiveWords: Int
    public let nonWhitespaceCharacters: Int
    public let totalCharacters: Int
    public let paragraphCount: Int
    public let cueCount: Int

    public static let empty = ScriptMetrics(
        cjkCharacters: 0,
        latinWords: 0,
        effectiveWords: 0,
        nonWhitespaceCharacters: 0,
        totalCharacters: 0,
        paragraphCount: 0,
        cueCount: 0
    )

    /// Estimate natural spoken duration (default 210 spoken units/min: CJK chars + English words).
    public func estimatedSpeechSeconds(wordsPerMinute: Double = 210) -> TimeInterval {
        guard effectiveWords > 0, wordsPerMinute > 0 else { return 0 }
        return Double(effectiveWords) / wordsPerMinute * 60.0
    }

    public static func analyze(_ text: String, parseMarkup: Bool = true) -> ScriptMetrics {
        guard !text.isEmpty else { return .empty }

        var cjk = 0
        var latinWords = 0
        var inLatinWord = false
        var nonWhitespace = 0
        var paragraphs = 0
        var cues = 0

        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                inLatinWord = false
                continue
            }

            let tagStrippedTrimmed = ScriptColorCodec.stripColorTags(from: trimmed)
                .trimmingCharacters(in: .whitespaces)

            // Detect chapter cue lines (# / ## / ### / ####)
            if headingMatch(for: tagStrippedTrimmed) != nil {
                cues += 1
                if parseMarkup {
                    inLatinWord = false
                    continue
                }
            }

            if parseMarkup && isDividerLine(tagStrippedTrimmed) {
                inLatinWord = false
                continue
            }

            let spokenLine = parseMarkup ? stripNonSpokenMarkdown(trimmed) : trimmed
            if spokenLine.trimmingCharacters(in: .whitespaces).isEmpty {
                inLatinWord = false
                continue
            }

            paragraphs += 1

            for scalar in spokenLine.unicodeScalars {
                if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                    nonWhitespace += 1
                }
                if isCJKScalar(scalar) {
                    cjk += 1
                    inLatinWord = false
                } else if CharacterSet.alphanumerics.contains(scalar) {
                    if !inLatinWord {
                        latinWords += 1
                        inLatinWord = true
                    }
                } else if scalar == "'" || scalar == "-" {
                    // Keep contractions / hyphenated words joined
                } else {
                    inLatinWord = false
                }
            }
            inLatinWord = false
        }

        return ScriptMetrics(
            cjkCharacters: cjk,
            latinWords: latinWords,
            effectiveWords: cjk + latinWords,
            nonWhitespaceCharacters: nonWhitespace,
            totalCharacters: ScriptColorCodec.stripColorTags(from: text).count,
            paragraphCount: paragraphs,
            cueCount: cues
        )
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "00:00" }
        let rounded = Int(seconds.rounded())
        let hours = rounded / 3600
        let minutes = (rounded % 3600) / 60
        let secs = rounded % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    fileprivate static func headingMatch(for trimmedLine: String) -> (level: Int, title: String)? {
        for (prefix, level) in [("#### ", 4), ("### ", 3), ("## ", 2), ("# ", 1)] {
            if trimmedLine.hasPrefix(prefix) {
                let title = String(trimmedLine.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                    .trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? nil : (level, title)
            }
        }
        return nil
    }

    fileprivate static func isDividerLine(_ trimmedLine: String) -> Bool {
        guard trimmedLine.count >= 3 else { return false }
        let set = CharacterSet(charactersIn: "-_*— ")
        let withoutSpaces = trimmedLine.replacingOccurrences(of: " ", with: "")
        guard withoutSpaces.count >= 3 else { return false }
        return trimmedLine.unicodeScalars.allSatisfy { set.contains($0) }
    }

    private static let imageRegex = try! NSRegularExpression(pattern: "!\\[[^\\]]*\\]\\([^)]+\\)")
    private static let linkRegex = try! NSRegularExpression(pattern: "\\[([^\\]]+)\\]\\([^)]+\\)")
    private static let stageCueRegex = try! NSRegularExpression(pattern: "【[^】]+】|\\[[^\\]]+\\](?!\\()")

    private static func stripNonSpokenMarkdown(_ line: String) -> String {
        // Strip HTML color / highlight tags first so tag attribute names never inflate word count
        var result = ScriptColorCodec.stripColorTags(from: line)

        // Remove Markdown image syntax ![alt](url)
        result = imageRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: ""
        )

        // Replace Markdown links [label](url) with spoken label only
        result = linkRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1"
        )

        // Remove non-spoken stage cues 【...】 and standalone [...]
        result = stageCueRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: " "
        )

        // Strip leading blockquote / bullet prefixes
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("> ") {
            result = String(trimmed.dropFirst(2))
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            result = String(trimmed.dropFirst(2))
        }

        // Remove emphasis / inline code markers
        result = result
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")

        return result
    }

    private static func isCJKScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF,   // CJK Unified Ideographs
             0x3400...0x4DBF,   // CJK Extension A
             0xF900...0xFAFF,   // CJK Compatibility Ideographs
             0x3040...0x309F,   // Hiragana
             0x30A0...0x30FF,   // Katakana
             0xAC00...0xD7AF:   // Hangul
            return true
        default:
            return false
        }
    }
}

public struct RenderedScript {
    public let attributedString: NSAttributedString
    public let cues: [ScriptCue]

    public init(attributedString: NSAttributedString, cues: [ScriptCue]) {
        self.attributedString = attributedString
        self.cues = cues
    }
}

public enum ScriptParser {
    /// Matches (in priority order):
    /// 0 (no capture): Markdown image ![alt](url) -> omitted
    /// 1: Markdown link [label](url) -> renders label cleanly
    /// 2: **bold** -> emphasis style
    /// 3: __bold__ -> emphasis style
    /// 4: `inline code` -> clean text without backticks
    /// 5: 【stage cue】 or standalone [stage cue] (not followed by '(') -> cue style
    private static let inlineRegex: NSRegularExpression = {
        try! NSRegularExpression(
            pattern: "!\\[[^\\]]*\\]\\([^)]+\\)|\\[([^\\]]+)\\]\\([^)]+\\)|\\*\\*(.+?)\\*\\*|__(.+?)__|`([^`]+)`|(【[^】]+】|\\[[^\\]]+\\](?!\\())"
        )
    }()

    public static func render(text: String, settings: PrompterSettings) -> RenderedScript {
        let theme = settings.theme
        let fontSize = CGFloat(settings.fontSize)
        let lineSpacing = max(2, fontSize * CGFloat(settings.lineHeightMultiple - 1.0))
        let paragraphSpacing = fontSize * 0.42

        let bodyParagraph = NSMutableParagraphStyle()
        bodyParagraph.lineSpacing = lineSpacing
        bodyParagraph.paragraphSpacing = paragraphSpacing
        bodyParagraph.lineBreakMode = .byWordWrapping
        bodyParagraph.alignment = settings.alignment.nsAlignment

        let baseFont = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let boldFont = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let cueFont = NSFont.systemFont(ofSize: max(16, fontSize * 0.84), weight: .semibold)

        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: theme.textColor,
            .paragraphStyle: bodyParagraph
        ]

        let output = NSMutableAttributedString()
        var cues: [ScriptCue] = []
        let lines = text.components(separatedBy: .newlines)

        for (index, rawLine) in lines.enumerated() {
            if index > 0 {
                output.append(NSAttributedString(string: "\n", attributes: baseAttributes))
            }

            let location = output.length

            if !settings.parseMarkup {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if let heading = ScriptMetrics.headingMatch(for: ScriptColorCodec.stripColorTags(from: trimmed)) {
                    cues.append(ScriptCue(
                        id: cues.count,
                        title: heading.title,
                        level: heading.level,
                        characterLocation: location,
                        sourceLine: index
                    ))
                }
                output.append(NSAttributedString(string: rawLine, attributes: baseAttributes))
                continue
            }

            // Stage 1: Strip color/highlight tags into an intermediate attributed string
            // preserving exact per-character color/highlight metadata even across nested Markdown (**...**).
            let staged = makeStagedLine(from: rawLine)
            let stagedPlain = staged.string
            let trimmedPlain = stagedPlain.trimmingCharacters(in: .whitespaces)

            if let heading = ScriptMetrics.headingMatch(for: trimmedPlain) {
                let cue = ScriptCue(
                    id: cues.count,
                    title: heading.title,
                    level: heading.level,
                    characterLocation: location,
                    sourceLine: index
                )
                cues.append(cue)

                let headingScale: CGFloat
                switch heading.level {
                case 1: headingScale = 1.12
                case 2: headingScale = 1.04
                default: headingScale = 0.96
                }
                let headingParagraph = NSMutableParagraphStyle()
                headingParagraph.lineSpacing = lineSpacing * 0.85
                headingParagraph.paragraphSpacingBefore = index == 0 ? 0 : fontSize * 0.35
                headingParagraph.paragraphSpacing = fontSize * 0.28
                headingParagraph.lineBreakMode = .byWordWrapping
                headingParagraph.alignment = settings.alignment.nsAlignment

                let headingAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: fontSize * headingScale, weight: .bold),
                    .foregroundColor: theme.headingColor,
                    .paragraphStyle: headingParagraph
                ]

                let badge = heading.level == 1 ? "▎ " : "· "
                output.append(NSAttributedString(string: badge, attributes: headingAttrs))

                let prefixChars = headingPrefixLength(in: stagedPlain)
                let titleRange = NSRange(location: prefixChars, length: max(0, (stagedPlain as NSString).length - prefixChars))
                appendStyledSlice(from: staged, range: titleRange, defaultAttrs: headingAttrs, theme: theme, into: output)
                continue
            }

            if ScriptMetrics.isDividerLine(trimmedPlain) {
                let dividerParagraph = NSMutableParagraphStyle()
                dividerParagraph.alignment = .center
                dividerParagraph.paragraphSpacing = paragraphSpacing
                let dividerAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: max(14, fontSize * 0.65), weight: .regular),
                    .foregroundColor: theme.dividerColor,
                    .paragraphStyle: dividerParagraph
                ]
                output.append(NSAttributedString(string: "───────────", attributes: dividerAttrs))
                continue
            }

            // Preprocess blockquotes (> text) and unordered bullets (- / * / +) while preserving character colors
            var lineAttrs = baseAttributes
            let effectiveStaged: NSAttributedString
            if trimmedPlain.hasPrefix("> ") {
                lineAttrs[.foregroundColor] = theme.textColor.withAlphaComponent(0.86)
                let dropCount = prefixOffset(in: stagedPlain, prefix: "> ")
                let body = NSMutableAttributedString(string: "“")
                body.append(staged.attributedSubstring(from: NSRange(location: dropCount, length: max(0, staged.length - dropCount))))
                body.append(NSAttributedString(string: "”"))
                effectiveStaged = body
            } else if trimmedPlain.hasPrefix("- ") || trimmedPlain.hasPrefix("* ") || trimmedPlain.hasPrefix("+ ") {
                let marker = trimmedPlain.hasPrefix("- ") ? "- " : (trimmedPlain.hasPrefix("* ") ? "* " : "+ ")
                let dropCount = prefixOffset(in: stagedPlain, prefix: marker)
                let body = NSMutableAttributedString(string: "• ")
                body.append(staged.attributedSubstring(from: NSRange(location: dropCount, length: max(0, staged.length - dropCount))))
                effectiveStaged = body
            } else {
                effectiveStaged = staged
            }

            // Stage 2: Parse inline Markdown while carrying forward explicit per-character colors & highlights
            let plain = effectiveStaged.string
            let nsLine = plain as NSString
            let matches = inlineRegex.matches(in: plain, range: NSRange(location: 0, length: nsLine.length))

            if matches.isEmpty {
                appendStyledSlice(
                    from: effectiveStaged,
                    range: NSRange(location: 0, length: nsLine.length),
                    defaultAttrs: lineAttrs,
                    theme: theme,
                    into: output
                )
                continue
            }

            var cursor = 0
            for match in matches {
                if match.range.location > cursor {
                    let plainRange = NSRange(location: cursor, length: match.range.location - cursor)
                    appendStyledSlice(from: effectiveStaged, range: plainRange, defaultAttrs: lineAttrs, theme: theme, into: output)
                }

                if match.range(at: 1).location != NSNotFound {
                    // Markdown link [label](url) -> spoken label only
                    appendStyledSlice(from: effectiveStaged, range: match.range(at: 1), defaultAttrs: lineAttrs, theme: theme, into: output)
                } else if match.range(at: 2).location != NSNotFound || match.range(at: 3).location != NSNotFound {
                    // **emphasis** or __emphasis__
                    let groupRange = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
                    var attrs = lineAttrs
                    attrs[.font] = boldFont
                    attrs[.foregroundColor] = theme.emphasisColor
                    appendStyledSlice(from: effectiveStaged, range: groupRange, defaultAttrs: attrs, theme: theme, into: output)
                } else if match.range(at: 4).location != NSNotFound {
                    // `inline code`
                    appendStyledSlice(from: effectiveStaged, range: match.range(at: 4), defaultAttrs: lineAttrs, theme: theme, into: output)
                } else if match.range(at: 5).location != NSNotFound {
                    // 【stage cue】 or standalone [stage cue]
                    var attrs = lineAttrs
                    attrs[.font] = cueFont
                    attrs[.foregroundColor] = theme.cueColor
                    appendStyledSlice(from: effectiveStaged, range: match.range(at: 5), defaultAttrs: attrs, theme: theme, into: output)
                }
                // Otherwise match was an image ![alt](url): intentionally omitted from teleprompter

                cursor = match.range.location + match.range.length
            }

            if cursor < nsLine.length {
                let tailRange = NSRange(location: cursor, length: nsLine.length - cursor)
                appendStyledSlice(from: effectiveStaged, range: tailRange, defaultAttrs: lineAttrs, theme: theme, into: output)
            }
        }

        return RenderedScript(attributedString: output, cues: cues)
    }

    private static func makeStagedLine(from rawLine: String) -> NSAttributedString {
        let runs = ScriptColorCodec.parseStyledRuns(from: rawLine)
        let staged = NSMutableAttributedString()
        for run in runs {
            var attrs: [NSAttributedString.Key: Any] = [:]
            if let fg = run.foregroundHex {
                attrs[.prompterColorHex] = fg
            }
            if let bg = run.backgroundHex {
                attrs[.prompterHighlightHex] = bg
            }
            staged.append(NSAttributedString(string: run.text, attributes: attrs))
        }
        return staged
    }

    private static func appendStyledSlice(
        from staged: NSAttributedString,
        range: NSRange,
        defaultAttrs: [NSAttributedString.Key: Any],
        theme: PrompterTheme,
        into output: NSMutableAttributedString
    ) {
        guard range.length > 0, range.location + range.length <= staged.length else { return }
        let ns = staged.string as NSString
        staged.enumerateAttributes(in: range) { runAttrs, subRange, _ in
            var merged = defaultAttrs
            if let fgHex = runAttrs[.prompterColorHex] as? String {
                merged[.foregroundColor] = ScriptColorCodec.adaptedForegroundColor(
                    hex: fgHex,
                    onDarkBackground: theme.isDark
                )
            }
            if let bgHex = runAttrs[.prompterHighlightHex] as? String {
                merged[.backgroundColor] = ScriptColorCodec.adaptedHighlightColor(
                    hex: bgHex,
                    onDarkBackground: theme.isDark
                )
            }
            let text = ns.substring(with: subRange)
            output.append(NSAttributedString(string: text, attributes: merged))
        }
    }

    private static func headingPrefixLength(in line: String) -> Int {
        let ns = line as NSString
        var idx = 0
        while idx < ns.length {
            let ch = ns.character(at: idx)
            if ch == 32 || ch == 9 { idx += 1 } else { break }
        }
        while idx < ns.length && ns.character(at: idx) == 35 { // '#'
            idx += 1
        }
        while idx < ns.length {
            let ch = ns.character(at: idx)
            if ch == 32 || ch == 9 { idx += 1 } else { break }
        }
        return idx
    }

    private static func prefixOffset(in line: String, prefix: String) -> Int {
        let ns = line as NSString
        var idx = 0
        while idx < ns.length {
            let ch = ns.character(at: idx)
            if ch == 32 || ch == 9 { idx += 1 } else { break }
        }
        return min(ns.length, idx + (prefix as NSString).length)
    }
}

public enum ScriptFormatter {
    /// Trims trailing spaces on each line and collapses 3+ consecutive newlines to 2.
    public static func cleanWhitespace(_ text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n").map { line in
            line.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression)
        }
        var cleaned: [String] = []
        var consecutiveEmpty = 0
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                consecutiveEmpty += 1
                if consecutiveEmpty <= 1 {
                    cleaned.append("")
                }
            } else {
                consecutiveEmpty = 0
                cleaned.append(line)
            }
        }
        return cleaned.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }
}
