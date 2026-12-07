import AppKit
import Foundation

public extension NSAttributedString.Key {
    /// Canonical hex text color (e.g. "#FF5A5F") tracked independently of Light/Dark adaptive rendering.
    static let prompterColorHex = NSAttributedString.Key("SuperPrompterColorHex")
    /// Canonical hex highlight color (e.g. "#FFD43B" or "default" for <mark>).
    static let prompterHighlightHex = NSAttributedString.Key("SuperPrompterHighlightHex")
}

public struct ScriptColorPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let hex: String
    public let hint: String

    public init(id: String, name: String, hex: String, hint: String) {
        self.id = id
        self.name = name
        self.hex = hex
        self.hint = hint
    }

    public static let all: [ScriptColorPreset] = [
        ScriptColorPreset(id: "red", name: "红色", hex: "#FF5A5F", hint: "警告 / 放慢 / 重点提醒"),
        ScriptColorPreset(id: "orange", name: "橙色", hex: "#FF922B", hint: "停顿 / 语气转折"),
        ScriptColorPreset(id: "yellow", name: "金黄", hex: "#FCC419", hint: "核心金句 / 重读"),
        ScriptColorPreset(id: "green", name: "翠绿", hex: "#20C997", hint: "微笑 / 轻松 / 互动"),
        ScriptColorPreset(id: "blue", name: "天蓝", hex: "#339AF0", hint: "数据 / 案例 / 冷静阐述"),
        ScriptColorPreset(id: "purple", name: "亮紫", hex: "#B197FC", hint: "专业术语 / 补充说明")
    ]

    public static let defaultHighlightHex = "#FFD43B"
}

public struct StyledRun: Equatable, Sendable {
    public var text: String
    public var foregroundHex: String?
    public var backgroundHex: String?

    public init(text: String, foregroundHex: String? = nil, backgroundHex: String? = nil) {
        self.text = text
        self.foregroundHex = foregroundHex
        self.backgroundHex = backgroundHex
    }
}

public enum ScriptColorCodec {
    // MARK: - CSS / Hex Color Parsing & Formatting

    private static let namedColors: [String: String] = [
        "red": "#FF5A5F",
        "crimson": "#DC143C",
        "darkred": "#C92A2A",
        "coral": "#FF7F50",
        "tomato": "#FF6347",
        "orange": "#FF922B",
        "darkorange": "#F76707",
        "gold": "#FCC419",
        "amber": "#FAB005",
        "yellow": "#FFD43B",
        "lime": "#82C91E",
        "green": "#20C997",
        "darkgreen": "#2B8A3E",
        "emerald": "#12B886",
        "teal": "#15AABF",
        "cyan": "#22B8CF",
        "aqua": "#22B8CF",
        "skyblue": "#4DABF7",
        "blue": "#339AF0",
        "dodgerblue": "#1C7ED6",
        "royalblue": "#3B5BDB",
        "navy": "#364FC7",
        "indigo": "#5C7CFA",
        "purple": "#B197FC",
        "violet": "#9775FA",
        "magenta": "#E64980",
        "fuchsia": "#E64980",
        "pink": "#F06595",
        "brown": "#A67C52",
        "gray": "#868E96",
        "grey": "#868E96",
        "white": "#FFFFFF",
        "black": "#000000"
    ]

    private static let rgbRegex = try! NSRegularExpression(
        pattern: "^rgba?\\(\\s*(\\d{1,3})\\s*,\\s*(\\d{1,3})\\s*,\\s*(\\d{1,3})(?:\\s*,\\s*[0-9.]+)?\\s*\\)$",
        options: .caseInsensitive
    )

    public static func normalizeColorString(_ raw: String) -> String? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"';"))
            .lowercased()
        guard !trimmed.isEmpty else { return nil }

        if let named = namedColors[trimmed] {
            return named
        }

        if trimmed.hasPrefix("#") {
            let hexPart = String(trimmed.dropFirst())
            if hexPart.count == 3, hexPart.allSatisfy(\.isHexDigit) {
                let chars = Array(hexPart)
                return "#\(chars[0])\(chars[0])\(chars[1])\(chars[1])\(chars[2])\(chars[2])".uppercased()
            }
            if hexPart.count == 6, hexPart.allSatisfy(\.isHexDigit) {
                return "#\(hexPart)".uppercased()
            }
            if hexPart.count == 8, hexPart.allSatisfy(\.isHexDigit) {
                return "#\(hexPart.prefix(6))".uppercased()
            }
            return nil
        }

        let ns = trimmed as NSString
        if let match = rgbRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
           let r = Int(ns.substring(with: match.range(at: 1))),
           let g = Int(ns.substring(with: match.range(at: 2))),
           let b = Int(ns.substring(with: match.range(at: 3)))
        {
            return String(format: "#%02X%02X%02X", min(255, r), min(255, g), min(255, b))
        }

        return nil
    }

    public static func nsColor(fromHex hex: String) -> NSColor? {
        guard let normalized = normalizeColorString(hex) else { return nil }
        let digits = String(normalized.dropFirst())
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    public static func hexString(from color: NSColor) -> String? {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        let r = Int((srgb.redComponent * 255.0).rounded())
        let g = Int((srgb.greenComponent * 255.0).rounded())
        let b = Int((srgb.blueComponent * 255.0).rounded())
        return String(
            format: "#%02X%02X%02X",
            min(max(r, 0), 255),
            min(max(g, 0), 255),
            min(max(b, 0), 255)
        )
    }

    /// Returns true if an imported Word/RTF foreground color is an intentional accent color
    /// rather than default black/white/dark-gray body text.
    public static func isIntentionalAccentColor(_ color: NSColor) -> Bool {
        guard let srgb = color.usingColorSpace(.sRGB) else { return false }
        guard srgb.alphaComponent >= 0.4 else { return false }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        // Pure black, near-black, pure white, or neutral gray are treated as default body text
        if s < 0.20 { return false }
        if b < 0.16 { return false }
        return true
    }

    /// Returns true if an imported Word/RTF background color is an intentional text highlight.
    public static func isIntentionalHighlightColor(_ color: NSColor) -> Bool {
        guard let srgb = color.usingColorSpace(.sRGB) else { return false }
        guard srgb.alphaComponent >= 0.20 else { return false }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        // Ignore white / transparent / near-white page background
        if s < 0.12 && b > 0.90 { return false }
        return true
    }

    /// Adjusts color brightness gently so colored text stays crisp on both dark prompter themes and light paper/editor themes.
    public static func adaptedForegroundColor(hex: String, onDarkBackground: Bool) -> NSColor {
        guard let base = nsColor(fromHex: hex), let srgb = base.usingColorSpace(.sRGB) else {
            return onDarkBackground ? .white : .labelColor
        }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        let luminance = 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent

        if onDarkBackground {
            // Lift very dark Word colors (e.g. dark blue #002060 or dark red #800000) so they pop on obsidian background
            if luminance < 0.24 {
                let liftedB = max(b, 0.88)
                let liftedS = min(max(s, 0.45), 0.85)
                return NSColor(hue: h, saturation: liftedS, brightness: liftedB, alpha: 1.0)
            }
            return srgb
        } else {
            // Deepen very bright yellow / cyan slightly on white backgrounds so text remains effortlessly readable
            if luminance > 0.70 {
                let deepenedB = min(b, 0.64)
                let deepenedS = min(max(s, 0.78), 1.0)
                return NSColor(hue: h, saturation: deepenedS, brightness: deepenedB, alpha: 1.0)
            }
            return srgb
        }
    }

    public static func adaptedHighlightColor(hex: String, onDarkBackground: Bool) -> NSColor {
        let base = nsColor(fromHex: hex) ?? nsColor(fromHex: ScriptColorPreset.defaultHighlightHex) ?? .systemYellow
        return base.withAlphaComponent(onDarkBackground ? 0.34 : 0.42)
    }

    // MARK: - Markdown Color / Highlight Tag Parser

    private static let tokenRegex = try! NSRegularExpression(
        pattern: "(<span\\b[^>]*>|</span>|<font\\b[^>]*>|</font>|<mark\\b[^>]*>|</mark>|==)",
        options: .caseInsensitive
    )
    private static let styleAttrRegex = try! NSRegularExpression(
        pattern: "style\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')",
        options: .caseInsensitive
    )
    private static let colorAttrRegex = try! NSRegularExpression(
        pattern: "\\bcolor\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))",
        options: .caseInsensitive
    )

    private enum TagKind {
        case span
        case font
        case mark
        case equalsHighlight
    }

    private struct ActiveStyleFrame {
        let kind: TagKind
        let foregroundHex: String?
        let backgroundHex: String?
    }

    /// Parses standard Markdown color tags (<span style="color/background:...>, <font color="...">, <mark>, ==...==)
    /// into flat styled text runs while preserving all other Markdown syntax (headings, **bold**, 【cues】, etc.).
    public static func parseStyledRuns(from markdown: String) -> [StyledRun] {
        guard !markdown.isEmpty else { return [] }
        let ns = markdown as NSString
        let matches = tokenRegex.matches(in: markdown, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty {
            return [StyledRun(text: markdown)]
        }

        // Pre-count `==` occurrences per line/string to avoid treating an unpaired literal `==` as open highlight
        var runs: [StyledRun] = []
        var stack: [ActiveStyleFrame] = []
        var cursor = 0

        func currentFG() -> String? {
            stack.reversed().compactMap(\.foregroundHex).first
        }

        func currentBG() -> String? {
            stack.reversed().compactMap(\.backgroundHex).first
        }

        func appendText(_ text: String) {
            guard !text.isEmpty else { return }
            let fg = currentFG()
            let bg = currentBG()
            if var last = runs.last, last.foregroundHex == fg, last.backgroundHex == bg {
                last.text += text
                runs[runs.count - 1] = last
            } else {
                runs.append(StyledRun(text: text, foregroundHex: fg, backgroundHex: bg))
            }
        }

        for (matchIndex, match) in matches.enumerated() {
            if match.range.location > cursor {
                let chunk = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                appendText(chunk)
            }

            let token = ns.substring(with: match.range)
            let lower = token.lowercased()

            if lower == "==" {
                if let openIdx = stack.lastIndex(where: { $0.kind == .equalsHighlight }) {
                    stack.remove(at: openIdx)
                } else {
                    // Only open `==` if there is a closing `==` later on the same line
                    let remainingMatches = matches[(matchIndex + 1)...]
                    let hasClosingOnSameLine = remainingMatches.contains { nextMatch in
                        guard ns.substring(with: nextMatch.range) == "==" else { return false }
                        let between = ns.substring(with: NSRange(
                            location: match.range.location + match.range.length,
                            length: nextMatch.range.location - (match.range.location + match.range.length)
                        ))
                        return !between.contains("\n")
                    }
                    if hasClosingOnSameLine {
                        stack.append(ActiveStyleFrame(
                            kind: .equalsHighlight,
                            foregroundHex: nil,
                            backgroundHex: ScriptColorPreset.defaultHighlightHex
                        ))
                    } else {
                        appendText(token)
                    }
                }
            } else if lower.hasPrefix("<span") {
                let parsed = parseSpanStyles(token)
                stack.append(ActiveStyleFrame(kind: .span, foregroundHex: parsed.fg, backgroundHex: parsed.bg))
            } else if lower == "</span>" {
                if let idx = stack.lastIndex(where: { $0.kind == .span }) {
                    stack.remove(at: idx)
                }
            } else if lower.hasPrefix("<font") {
                let fg = parseFontColor(token)
                stack.append(ActiveStyleFrame(kind: .font, foregroundHex: fg, backgroundHex: nil))
            } else if lower == "</font>" {
                if let idx = stack.lastIndex(where: { $0.kind == .font }) {
                    stack.remove(at: idx)
                }
            } else if lower.hasPrefix("<mark") {
                let parsed = parseSpanStyles(token)
                stack.append(ActiveStyleFrame(
                    kind: .mark,
                    foregroundHex: parsed.fg,
                    backgroundHex: parsed.bg ?? ScriptColorPreset.defaultHighlightHex
                ))
            } else if lower == "</mark>" {
                if let idx = stack.lastIndex(where: { $0.kind == .mark }) {
                    stack.remove(at: idx)
                }
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < ns.length {
            appendText(ns.substring(from: cursor))
        }

        return runs
    }

    /// Removes all Markdown color & highlight tags (<span ...>, <font ...>, <mark>, ==) leaving clean text.
    public static func stripColorTags(from markdown: String) -> String {
        parseStyledRuns(from: markdown).map(\.text).joined()
    }

    // MARK: - Standard Markdown Serialization

    /// Serializes an attributed string with `.prompterColorHex` and `.prompterHighlightHex`
    /// into clean, standard Markdown using `<span style="color:#RRGGBB">` and `<mark>`.
    /// Never wraps across newlines or Markdown heading prefixes (`# `) so Markdown block parsing stays valid.
    public static func serializeToMarkdown(from attributed: NSAttributedString) -> String {
        let fullLength = attributed.length
        guard fullLength > 0 else { return "" }

        var runs: [StyledRun] = []
        attributed.enumerateAttributes(in: NSRange(location: 0, length: fullLength)) { attrs, range, _ in
            let substring = (attributed.string as NSString).substring(with: range)
            let fg = (attrs[.prompterColorHex] as? String).flatMap { normalizeColorString($0) }
            let bg = (attrs[.prompterHighlightHex] as? String).flatMap { normalizeColorString($0) }
            if var last = runs.last, last.foregroundHex == fg, last.backgroundHex == bg {
                last.text += substring
                runs[runs.count - 1] = last
            } else {
                runs.append(StyledRun(text: substring, foregroundHex: fg, backgroundHex: bg))
            }
        }

        return serializeRunsToMarkdown(runs)
    }

    public static func serializeRunsToMarkdown(_ runs: [StyledRun]) -> String {
        // Split runs cleanly at line boundaries so tags never cross newline breaks
        var lines: [[StyledRun]] = [[]]

        for run in runs {
            let parts = run.text.components(separatedBy: "\n")
            for (idx, part) in parts.enumerated() {
                if idx > 0 {
                    lines.append([])
                }
                if !part.isEmpty {
                    lines[lines.count - 1].append(
                        StyledRun(text: part, foregroundHex: run.foregroundHex, backgroundHex: run.backgroundHex)
                    )
                }
            }
        }

        return lines.map { serializeSingleLine($0) }.joined(separator: "\n")
    }

    private static func serializeSingleLine(_ lineRuns: [StyledRun]) -> String {
        guard !lineRuns.isEmpty else { return "" }

        // Keep Markdown heading prefix (# / ## / ### / #### ) outside color tags so chapter navigation always works
        var runs = lineRuns
        var leadingPrefix = ""
        if let first = runs.first {
            for prefix in ["#### ", "### ", "## ", "# "] {
                if first.text.hasPrefix(prefix) {
                    leadingPrefix = prefix
                    let remainder = String(first.text.dropFirst(prefix.count))
                    if remainder.isEmpty {
                        runs.removeFirst()
                    } else {
                        runs[0].text = remainder
                    }
                    break
                }
            }
        }

        var result = leadingPrefix
        for run in runs {
            result += wrapSegment(run.text, foregroundHex: run.foregroundHex, backgroundHex: run.backgroundHex)
        }
        return result
    }

    public static func wrapSegment(_ text: String, foregroundHex: String?, backgroundHex: String?) -> String {
        guard !text.isEmpty else { return "" }
        guard text.rangeOfCharacter(from: .whitespaces.inverted) != nil else {
            return text
        }

        let fg = foregroundHex.flatMap { normalizeColorString($0) }
        let bg = backgroundHex.flatMap { normalizeColorString($0) }

        switch (fg, bg) {
        case (nil, nil):
            return text
        case (let fg?, nil):
            return "<span style=\"color:\(fg)\">\(text)</span>"
        case (nil, let bg?):
            if bg.caseInsensitiveCompare(ScriptColorPreset.defaultHighlightHex) == .orderedSame {
                return "<mark>\(text)</mark>"
            }
            return "<span style=\"background-color:\(bg)\">\(text)</span>"
        case (let fg?, let bg?):
            if bg.caseInsensitiveCompare(ScriptColorPreset.defaultHighlightHex) == .orderedSame {
                return "<mark><span style=\"color:\(fg)\">\(text)</span></mark>"
            }
            return "<span style=\"color:\(fg);background-color:\(bg)\">\(text)</span>"
        }
    }

    // MARK: - Private HTML Attribute Parsing Helpers

    private static func parseSpanStyles(_ openTag: String) -> (fg: String?, bg: String?) {
        let ns = openTag as NSString
        guard let styleMatch = styleAttrRegex.firstMatch(in: openTag, range: NSRange(location: 0, length: ns.length)) else {
            return (nil, nil)
        }
        let styleRange = styleMatch.range(at: 1).location != NSNotFound ? styleMatch.range(at: 1) : styleMatch.range(at: 2)
        guard styleRange.location != NSNotFound else { return (nil, nil) }
        let styleBody = ns.substring(with: styleRange)

        var fg: String?
        var bg: String?
        for declaration in styleBody.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let prop = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let val = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if prop == "color" {
                fg = normalizeColorString(val)
            } else if prop == "background" || prop == "background-color" {
                bg = normalizeColorString(val)
            }
        }
        return (fg, bg)
    }

    private static func parseFontColor(_ openTag: String) -> String? {
        let ns = openTag as NSString
        guard let match = colorAttrRegex.firstMatch(in: openTag, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        for group in 1...3 {
            let r = match.range(at: group)
            if r.location != NSNotFound {
                return normalizeColorString(ns.substring(with: r))
            }
        }
        return nil
    }
}
