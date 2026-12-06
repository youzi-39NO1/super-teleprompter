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

            // Detect chapter cue lines (# / ## / ### / ####)
            if headingMatch(for: trimmed) != nil {
                cues += 1
                if parseMarkup {
                    inLatinWord = false
                    continue
                }
            }

            if parseMarkup && isDividerLine(trimmed) {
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
            totalCharacters: text.count,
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
        var result = line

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
    /// 1: Markdown image ![alt](url) -> skipped in prompter
    /// 2: Markdown link [label](url) -> renders label cleanly
    /// 3: **bold** -> emphasis style
    /// 4: __bold__ -> emphasis style
    /// 5: `inline code` -> clean text without backticks
    /// 6: 【stage cue】 or standalone [stage cue] (not followed by '(') -> cue style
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

            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let location = output.length

            if let heading = ScriptMetrics.headingMatch(for: trimmed) {
                let cue = ScriptCue(
                    id: cues.count,
                    title: heading.title,
                    level: heading.level,
                    characterLocation: location,
                    sourceLine: index
                )
                cues.append(cue)

                if settings.parseMarkup {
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

                    let badge = heading.level == 1 ? "▎ " : "· "
                    let headingAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: fontSize * headingScale, weight: .bold),
                        .foregroundColor: theme.headingColor,
                        .paragraphStyle: headingParagraph
                    ]
                    output.append(NSAttributedString(string: badge + heading.title, attributes: headingAttrs))
                    continue
                }
            }

            if settings.parseMarkup && ScriptMetrics.isDividerLine(trimmed) {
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

            if !settings.parseMarkup {
                output.append(NSAttributedString(string: rawLine, attributes: baseAttributes))
                continue
            }

            // Preprocess Markdown blockquotes (> text) and unordered bullets (- / * / +)
            var processedLine = rawLine
            var lineAttrs = baseAttributes
            if trimmed.hasPrefix("> ") {
                let content = String(trimmed.dropFirst(2))
                processedLine = "“\(content)”"
                lineAttrs[.foregroundColor] = theme.textColor.withAlphaComponent(0.86)
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                let content = String(trimmed.dropFirst(2))
                processedLine = "• \(content)"
            }

            // Parse inline Markdown links, images, **emphasis**, `code`, and 【cue】 / [cue]
            let nsLine = processedLine as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = inlineRegex.matches(in: processedLine, range: fullRange)

            if matches.isEmpty {
                output.append(NSAttributedString(string: processedLine, attributes: lineAttrs))
                continue
            }

            var cursor = 0
            for match in matches {
                if match.range.location > cursor {
                    let plainRange = NSRange(location: cursor, length: match.range.location - cursor)
                    let plainText = nsLine.substring(with: plainRange)
                    output.append(NSAttributedString(string: plainText, attributes: lineAttrs))
                }

                if match.range(at: 1).location != NSNotFound {
                    // Markdown link [label](url) -> spoken label only
                    let label = nsLine.substring(with: match.range(at: 1))
                    output.append(NSAttributedString(string: label, attributes: lineAttrs))
                } else if match.range(at: 2).location != NSNotFound || match.range(at: 3).location != NSNotFound {
                    // **emphasis** or __emphasis__
                    let groupRange = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
                    let emphasized = nsLine.substring(with: groupRange)
                    var attrs = lineAttrs
                    attrs[.font] = boldFont
                    attrs[.foregroundColor] = theme.emphasisColor
                    output.append(NSAttributedString(string: emphasized, attributes: attrs))
                } else if match.range(at: 4).location != NSNotFound {
                    // `inline code` -> strip backticks
                    let codeText = nsLine.substring(with: match.range(at: 4))
                    output.append(NSAttributedString(string: codeText, attributes: lineAttrs))
                } else if match.range(at: 5).location != NSNotFound {
                    // 【stage cue】 or standalone [stage cue]
                    let fullToken = nsLine.substring(with: match.range(at: 5))
                    var attrs = lineAttrs
                    attrs[.font] = cueFont
                    attrs[.foregroundColor] = theme.cueColor
                    output.append(NSAttributedString(string: fullToken, attributes: attrs))
                }
                // Otherwise match was an image ![alt](url): intentionally omitted from teleprompter reading view

                cursor = match.range.location + match.range.length
            }

            if cursor < nsLine.length {
                let tail = nsLine.substring(from: cursor)
                output.append(NSAttributedString(string: tail, attributes: lineAttrs))
            }
        }

        return RenderedScript(attributedString: output, cues: cues)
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
