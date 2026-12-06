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
            rawContent = try readRichDocument(
                from: url,
                preferredTypes: [.officeOpenXML, .docFormat, .rtf, .html]
            )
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
            let trimmedLine = rawParagraph.trimmingCharacters(in: .newlines)

            var headerLevel = 0
            if range.location < attributed.length,
               let style = attributed.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            {
                headerLevel = style.headerLevel
            }

            let trimmedContent = trimmedLine.trimmingCharacters(in: .whitespaces)
            if headerLevel >= 1 && headerLevel <= 4 && !trimmedContent.isEmpty && !trimmedContent.hasPrefix("#") {
                let hashes = String(repeating: "#", count: min(headerLevel, 3))
                paragraphs.append("\(hashes) \(trimmedContent)")
            } else {
                paragraphs.append(trimmedLine)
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
