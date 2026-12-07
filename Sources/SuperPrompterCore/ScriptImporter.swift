import AppKit
import Foundation
import UniformTypeIdentifiers

public enum ImportedFormat: String, Equatable, Sendable {
    case wordDocx = "Word (.docx)"
    case wordDoc = "Word (.doc)"
    case markdown = "Markdown"
    case rtf = "RTF"
    case openDocument = "OpenDocument"
    case plainText = "纯文本"
}

public struct ImportedScript: Equatable, Sendable {
    public let title: String
    public let content: String
    public let format: ImportedFormat

    public init(title: String, content: String, format: ImportedFormat) {
        self.title = title
        self.content = content
        self.format = format
    }
}

public enum ScriptImportError: LocalizedError {
    case unreadableDocument(String)
    case emptyDocument(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableDocument(let name):
            return "无法解析「\(name)」，请确认文件未损坏且未加密。"
        case .emptyDocument(let name):
            return "「\(name)」中没有可提取的文字内容。"
        }
    }
}

public enum ScriptImporter {
    public static let supportedExtensions: Set<String> = [
        "docx", "doc",
        "md", "markdown", "mdown", "mkd",
        "txt", "text",
        "rtf", "rtfd", "odt"
    ]

    public static var allowedContentTypes: [UTType] {
        var types: [UTType] = [.plainText, .text, .rtf, .rtfd]

        let explicitIdentifiers = [
            "org.openxmlformats.wordprocessingml.document", // .docx
            "com.microsoft.word.doc",                      // .doc
            "net.daringfireball.markdown",                 // .md
            "org.oasis-open.opendocument.text"             // .odt
        ]
        for identifier in explicitIdentifiers {
            if let utType = UTType(identifier), !types.contains(utType) {
                types.append(utType)
            }
        }

        let extensions = ["docx", "doc", "md", "markdown", "mdown", "mkd", "odt", "txt"]
        for ext in extensions {
            if let utType = UTType(filenameExtension: ext), !types.contains(utType) {
                types.append(utType)
            }
        }

        return types
    }

    public static func detectFormat(for url: URL) -> ImportedFormat {
        switch url.pathExtension.lowercased() {
        case "docx":
            return .wordDocx
        case "doc":
            return .wordDoc
        case "md", "markdown", "mdown", "mkd":
            return .markdown
        case "rtf", "rtfd":
            return .rtf
        case "odt":
            return .openDocument
        default:
            return .plainText
        }
    }

    /// Reads Word (.docx / .doc), Markdown (.md / .markdown), RTF, ODT, or plain text into clean script content.
    /// Call on the main thread when importing Word / RTF documents (AppKit document readers).
    @MainActor
    public static func importScript(from url: URL) throws -> ImportedScript {
        let format = detectFormat(for: url)
        let rawContent: String

        switch format {
        case .wordDocx:
            if let xmlText = try? DocxXMLReader.readMarkdown(from: url),
               xmlText.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
            {
                rawContent = xmlText
            } else {
                rawContent = try readRichDocument(
                    from: url,
                    preferredTypes: [.officeOpenXML, .docFormat, .rtf, .html]
                )
            }
        case .wordDoc:
            rawContent = try readRichDocument(
                from: url,
                preferredTypes: [.docFormat, .officeOpenXML, .rtf, .html]
            )
        case .openDocument:
            rawContent = try readRichDocument(
                from: url,
                preferredTypes: [.openDocument, .officeOpenXML]
            )
        case .rtf:
            rawContent = try readRichDocument(
                from: url,
                preferredTypes: [.rtf, .rtfd]
            )
        case .markdown, .plainText:
            rawContent = try readPlainTextWithEncodingDetection(from: url)
        }

        let cleaned = normalizeImportedText(rawContent, format: format)
        guard cleaned.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil else {
            throw ScriptImportError.emptyDocument(url.lastPathComponent)
        }

        let baseName = url.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = baseName.isEmpty ? "导入稿件" : baseName
        return ImportedScript(title: title, content: cleaned, format: format)
    }

    // MARK: - Rich Document Readers (Word / RTF / ODT)

    @MainActor
    private static func readRichDocument(
        from url: URL,
        preferredTypes: [NSAttributedString.DocumentType]
    ) throws -> String {
        for docType in preferredTypes {
            if let attr = try? NSAttributedString(
                url: url,
                options: [.documentType: docType],
                documentAttributes: nil
            ) {
                let text = extractTextPreservingHeadings(from: attr)
                if text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil {
                    return text
                }
            }
        }

        // Auto-detect fallback (handles misnamed HTML/RTF/Word files)
        if let attr = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
            let text = extractTextPreservingHeadings(from: attr)
            if text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil {
                return text
            }
        }

        // Plain-text fallback ONLY if the file does not look like a binary ZIP (PK..) or OLE2 Word binary
        if let data = try? Data(contentsOf: url), !looksLikeBinaryOfficeFile(data) {
            if let decoded = decodeTextData(data) {
                return decoded
            }
        }

        throw ScriptImportError.unreadableDocument(url.lastPathComponent)
    }

    private static func extractTextPreservingHeadings(from attributed: NSAttributedString) -> String {
        let ns = attributed.string as NSString
        guard ns.length > 0 else { return "" }

        var paragraphs: [String] = []
        var location = 0
        while location < ns.length {
            let range = ns.paragraphRange(for: NSRange(location: location, length: 0))
            let rawParagraph = ns.substring(with: range)

            // Trim trailing newline length so we only enumerate visible paragraph characters
            var contentLength = range.length
            while contentLength > 0 {
                let ch = ns.character(at: range.location + contentLength - 1)
                if ch == 10 || ch == 13 { contentLength -= 1 } else { break }
            }

            let contentRange = NSRange(location: range.location, length: contentLength)
            var headerLevel = 0
            if range.location < attributed.length,
               let style = attributed.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            {
                headerLevel = style.headerLevel
            }

            if contentLength == 0 {
                paragraphs.append("")
            } else {
                var runs: [StyledRun] = []
                attributed.enumerateAttributes(in: contentRange) { attrs, subRange, _ in
                    let piece = ns.substring(with: subRange)
                        .replacingOccurrences(of: "\u{FFFC}", with: "")
                        .replacingOccurrences(of: "\u{000B}", with: "\n")
                        .replacingOccurrences(of: "\u{2028}", with: "\n")
                        .replacingOccurrences(of: "\u{2029}", with: "\n\n")
                        .replacingOccurrences(of: "\u{000C}", with: "\n\n")
                        .replacingOccurrences(of: "\u{00A0}", with: " ")
                    guard !piece.isEmpty else { return }
                    var fgHex: String?
                    if let fg = attrs[.foregroundColor] as? NSColor,
                       ScriptColorCodec.isIntentionalAccentColor(fg)
                    {
                        fgHex = ScriptColorCodec.hexString(from: fg)
                    }
                    var bgHex: String?
                    if let bg = attrs[.backgroundColor] as? NSColor,
                       ScriptColorCodec.isIntentionalHighlightColor(bg)
                    {
                        bgHex = ScriptColorCodec.hexString(from: bg)
                    }

                    if var last = runs.last, last.foregroundHex == fgHex, last.backgroundHex == bgHex {
                        last.text += piece
                        runs[runs.count - 1] = last
                    } else {
                        runs.append(StyledRun(text: piece, foregroundHex: fgHex, backgroundHex: bgHex))
                    }
                }

                let serialized = ScriptColorCodec.serializeRunsToMarkdown(runs)
                let plainTrimmed = rawParagraph.trimmingCharacters(in: .whitespacesAndNewlines)
                if headerLevel >= 1 && headerLevel <= 4 && !plainTrimmed.isEmpty && !plainTrimmed.hasPrefix("#") {
                    let hashes = String(repeating: "#", count: min(headerLevel, 3))
                    paragraphs.append("\(hashes) \(serialized.trimmingCharacters(in: .whitespaces))")
                } else {
                    paragraphs.append(serialized)
                }
            }

            location = range.location + range.length
        }

        return paragraphs.joined(separator: "\n")
    }

    private static func looksLikeBinaryOfficeFile(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let bytes = [UInt8](data.prefix(4))
        // ZIP header (PK\x03\x04) for .docx / .odt
        if bytes[0] == 0x50 && bytes[1] == 0x4B { return true }
        // OLE2 Compound Document (\xD0\xCF\x11\xE0) for legacy .doc
        if bytes[0] == 0xD0 && bytes[1] == 0xCF && bytes[2] == 0x11 && bytes[3] == 0xE0 { return true }
        return false
    }

    // MARK: - Plain Text & Markdown Encoding Detection

    private static func readPlainTextWithEncodingDetection(from url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let decoded = decodeTextData(data) {
            return decoded
        }
        var usedEncoding = String.Encoding.utf8
        return try String(contentsOf: url, usedEncoding: &usedEncoding)
    }

    public static func decodeTextData(_ data: Data) -> String? {
        if data.isEmpty { return "" }

        // 1. UTF-8 (handles BOM & standard UTF-8)
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }

        // 2. UTF-16 with BOM
        if data.count >= 2 {
            let b0 = data[data.startIndex]
            let b1 = data[data.startIndex + 1]
            if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                if let utf16 = String(data: data, encoding: .utf16) {
                    return utf16
                }
            }
        }

        // 3. GB18030 (superset of GBK / GB2312 — common on Windows Chinese .txt / .md files)
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        if let gbString = String(data: data, encoding: String.Encoding(rawValue: gb18030)) {
            return gbString
        }

        // 4. UTF-16 fallback without BOM
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }

        return nil
    }

    // MARK: - Normalization

    private static func normalizeImportedText(_ raw: String, format: ImportedFormat) -> String {
        var text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "") // UTF-8 BOM
            .replacingOccurrences(of: "\u{FFFC}", with: "") // Embedded image / object placeholder from Word/RTF
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{000B}", with: "\n")     // Word Shift+Enter soft break
            .replacingOccurrences(of: "\u{2028}", with: "\n")     // Unicode line separator
            .replacingOccurrences(of: "\u{2029}", with: "\n\n")   // Unicode paragraph separator
            .replacingOccurrences(of: "\u{000C}", with: "\n\n")   // Page break
            .replacingOccurrences(of: "\u{00A0}", with: " ")      // Non-breaking space

        switch format {
        case .wordDocx, .wordDoc, .rtf, .openDocument:
            text = ScriptFormatter.cleanWhitespace(text)
        case .markdown, .plainText:
            // Preserve user's Markdown formatting while trimming only leading/trailing empty newlines
            text = text.trimmingCharacters(in: .newlines)
        }

        return text
    }
}

// MARK: - Native DOCX word/document.xml Reader (Preserves Word Colors, Highlights & Headings)

private final class DocxXMLReader: NSObject, XMLParserDelegate {
    private static let wordHighlightPalette: [String: String] = [
        "yellow": "#FFD43B",
        "darkyellow": "#FAB005",
        "green": "#38D9A9",
        "darkgreen": "#2B8A3E",
        "cyan": "#22B8CF",
        "darkcyan": "#15AABF",
        "magenta": "#E64980",
        "darkmagenta": "#C2255C",
        "blue": "#4DABF7",
        "darkblue": "#339AF0",
        "red": "#FF5A5F",
        "darkred": "#C92A2A",
        "lightgray": "#ADB5BD",
        "darkgray": "#868E96"
    ]

    private var paragraphs: [String] = []
    private var inParagraph = false
    private var currentHeadingLevel = 0
    private var currentRuns: [StyledRun] = []

    private var inRun = false
    private var inRunProps = false
    private var inText = false
    private var runText = ""
    private var runFG: String?
    private var runBG: String?

    static func readMarkdown(from url: URL) throws -> String? {
        guard let xmlData = extractDocumentXML(from: url), !xmlData.isEmpty else {
            return nil
        }
        let reader = DocxXMLReader()
        let parser = XMLParser(data: xmlData)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        return reader.paragraphs.joined(separator: "\n")
    }

    private static func extractDocumentXML(from url: URL) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, "word/document.xml"]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()
        do {
            try process.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch {
            return nil
        }
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = localName(elementName)
        switch local {
        case "p":
            inParagraph = true
            currentHeadingLevel = 0
            currentRuns = []
        case "pStyle" where inParagraph && !inRun:
            if let val = attributeValue(in: attributeDict, local: "val") {
                currentHeadingLevel = headingLevel(fromStyleID: val)
            }
        case "outlineLvl" where inParagraph && !inRun:
            if currentHeadingLevel == 0,
               let val = attributeValue(in: attributeDict, local: "val"),
               let lvl = Int(val), lvl >= 0 && lvl <= 3
            {
                currentHeadingLevel = lvl + 1
            }
        case "r" where inParagraph:
            inRun = true
            runText = ""
            runFG = nil
            runBG = nil
        case "rPr" where inRun:
            inRunProps = true
        case "color" where inRunProps:
            if let val = attributeValue(in: attributeDict, local: "val"),
               val.lowercased() != "auto",
               let hex = ScriptColorCodec.normalizeColorString(val.hasPrefix("#") ? val : "#\(val)"),
               let color = ScriptColorCodec.nsColor(fromHex: hex),
               ScriptColorCodec.isIntentionalAccentColor(color)
            {
                runFG = hex
            }
        case "highlight" where inRunProps:
            if let val = attributeValue(in: attributeDict, local: "val")?.lowercased(),
               val != "none",
               let hex = Self.wordHighlightPalette[val]
            {
                runBG = hex
            }
        case "shd" where inRunProps:
            if runBG == nil,
               let fill = attributeValue(in: attributeDict, local: "fill"),
               fill.lowercased() != "auto",
               let hex = ScriptColorCodec.normalizeColorString(fill.hasPrefix("#") ? fill : "#\(fill)"),
               let color = ScriptColorCodec.nsColor(fromHex: hex),
               ScriptColorCodec.isIntentionalHighlightColor(color)
            {
                runBG = hex
            }
        case "t" where inRun:
            inText = true
        case "tab" where inRun:
            runText += " "
        case "br" where inRun:
            runText += "\n"
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText {
            runText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = localName(elementName)
        switch local {
        case "t":
            inText = false
        case "rPr":
            inRunProps = false
        case "r" where inRun:
            inRun = false
            if !runText.isEmpty {
                if var last = currentRuns.last, last.foregroundHex == runFG, last.backgroundHex == runBG {
                    last.text += runText
                    currentRuns[currentRuns.count - 1] = last
                } else {
                    currentRuns.append(StyledRun(text: runText, foregroundHex: runFG, backgroundHex: runBG))
                }
            }
        case "p" where inParagraph:
            inParagraph = false
            let serialized = ScriptColorCodec.serializeRunsToMarkdown(currentRuns)
            let plain = ScriptColorCodec.stripColorTags(from: serialized).trimmingCharacters(in: .whitespacesAndNewlines)
            if currentHeadingLevel >= 1 && currentHeadingLevel <= 4 && !plain.isEmpty && !plain.hasPrefix("#") {
                let hashes = String(repeating: "#", count: min(currentHeadingLevel, 3))
                paragraphs.append("\(hashes) \(serialized.trimmingCharacters(in: .whitespaces))")
            } else {
                paragraphs.append(serialized)
            }
        default:
            break
        }
    }

    private func localName(_ element: String) -> String {
        if let idx = element.lastIndex(of: ":") {
            return String(element[element.index(after: idx)...])
        }
        return element
    }

    private func attributeValue(in dict: [String: String], local: String) -> String? {
        if let direct = dict["w:\(local)"] ?? dict[local] {
            return direct
        }
        for (key, value) in dict where localName(key) == local {
            return value
        }
        return nil
    }

    private func headingLevel(fromStyleID raw: String) -> Int {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "heading1" || lower == "heading 1" || lower == "1" || lower == "标题 1" || lower == "标题1" { return 1 }
        if lower == "heading2" || lower == "heading 2" || lower == "2" || lower == "标题 2" || lower == "标题2" { return 2 }
        if lower == "heading3" || lower == "heading 3" || lower == "3" || lower == "标题 3" || lower == "标题3" { return 3 }
        if lower == "heading4" || lower == "heading 4" || lower == "4" || lower == "标题 4" || lower == "标题4" { return 4 }
        return 0
    }
}
