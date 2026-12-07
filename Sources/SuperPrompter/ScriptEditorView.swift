import AppKit
import SuperPrompterCore
import SwiftUI

enum ScriptEditorMode: String, CaseIterable, Identifiable {
    case wysiwyg = "所见即所得"
    case markdownSource = "MD 源码"

    var id: String { rawValue }
}

@MainActor
final class ScriptEditorController: ObservableObject {
    weak var coordinator: ScriptRichTextEditor.Coordinator?

    func applyTextColor(hex: String) {
        coordinator?.applyTextColor(hex: hex)
    }

    func toggleHighlight(hex: String = ScriptColorPreset.defaultHighlightHex) {
        coordinator?.toggleHighlight(hex: hex)
    }

    func clearColor() {
        coordinator?.clearColor()
    }

    func insertChapter() {
        coordinator?.insertBlockSnippet("# 新章节", selectToken: "新章节")
    }

    func insertStageCue() {
        coordinator?.insertInlineOrWrap(prefix: "【", suffix: "】", placeholder: "停顿一秒，微笑看镜头")
    }

    func wrapEmphasis() {
        coordinator?.insertInlineOrWrap(prefix: "**", suffix: "**", placeholder: "重点关键词")
    }

    func insertDivider() {
        coordinator?.insertBlockSnippet("---", selectToken: nil)
    }
}

// MARK: - Custom NSTextView Handling Smart Paste & Appearance Changes

@MainActor
fileprivate final class PrompterEditorTextView: NSTextView {
    var editorMode: ScriptEditorMode = .wysiwyg
    var onAppearanceDidChange: (() -> Void)?
    var onSmartPasteAttributed: ((NSAttributedString) -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceDidChange?()
    }

    override func paste(_ sender: Any?) {
        if editorMode == .markdownSource {
            pasteAsPlainText(sender)
            return
        }

        // In WYSIWYG mode, preserve intentional foreground/highlight colors when pasting from Word/Web,
        // while normalizing font/size/line spacing to keep the editor crisp and uniform.
        let pb = NSPasteboard.general
        if let rtfData = pb.data(forType: .rtf),
           let attr = try? NSAttributedString(data: rtfData, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        {
            onSmartPasteAttributed?(attr)
            return
        }
        if let htmlData = pb.data(forType: .html),
           let attr = try? NSAttributedString(data: htmlData, options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil)
        {
            onSmartPasteAttributed?(attr)
            return
        }
        pasteAsPlainText(sender)
    }
}

// MARK: - SwiftUI NSViewRepresentable Wrapper

struct ScriptRichTextEditor: NSViewRepresentable {
    @Binding var markdown: String
    var scriptID: UUID
    var mode: ScriptEditorMode
    var controller: ScriptEditorController

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let textView = PrompterEditorTextView()
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)

        // Never auto-mangle quotes or dashes inside Markdown tags (<span style="..."> / ---)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false

        scroll.documentView = textView

        let coordinator = context.coordinator
        coordinator.textView = textView
        controller.coordinator = coordinator

        textView.onAppearanceDidChange = { [weak coordinator] in
            coordinator?.refreshVisualColorsForAppearance()
        }
        textView.onSmartPasteAttributed = { [weak coordinator] pasted in
            coordinator?.handleSmartPaste(pasted)
        }

        coordinator.loadFromMarkdown(markdown, mode: mode, scriptID: scriptID)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        controller.coordinator = coordinator

        guard let textView = coordinator.textView else { return }
        textView.editorMode = mode

        let switchedScript = scriptID != coordinator.lastScriptID
        let switchedMode = mode != coordinator.lastMode
        let externallyChanged = markdown != coordinator.lastSyncedMarkdown

        if switchedScript || switchedMode {
            coordinator.loadFromMarkdown(markdown, mode: mode, scriptID: scriptID)
        } else if externallyChanged && !textView.hasMarkedText() {
            coordinator.loadFromMarkdown(markdown, mode: mode, scriptID: scriptID, preserveSelection: true)
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ScriptRichTextEditor
        fileprivate weak var textView: PrompterEditorTextView?
        var lastSyncedMarkdown: String = ""
        var lastScriptID: UUID?
        var lastMode: ScriptEditorMode = .wysiwyg
        private var isProgrammaticUpdate = false

        private static let sourceTagRegex = try! NSRegularExpression(
            pattern: "(<span\\b[^>]*>|</span>|<font\\b[^>]*>|</font>|<mark\\b[^>]*>|</mark>|==)",
            options: .caseInsensitive
        )

        init(parent: ScriptRichTextEditor) {
            self.parent = parent
        }

        private var isDarkAppearance: Bool {
            guard let match = textView?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) else {
                return false
            }
            return match == .darkAqua
        }

        private var baseParagraphStyle: NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 6
            return style
        }

        private var baseFont: NSFont {
            lastMode == .markdownSource
                ? NSFont.monospacedSystemFont(ofSize: 14.5, weight: .regular)
                : NSFont.systemFont(ofSize: 16.5, weight: .regular)
        }

        private var defaultTypingAttributes: [NSAttributedString.Key: Any] {
            [
                .font: baseFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: baseParagraphStyle
            ]
        }

        // MARK: - Loading & Syncing

        func loadFromMarkdown(
            _ markdown: String,
            mode: ScriptEditorMode,
            scriptID: UUID,
            preserveSelection: Bool = false
        ) {
            guard let textView, let storage = textView.textStorage else { return }
            let oldSelection = textView.selectedRange()

            isProgrammaticUpdate = true
            defer { isProgrammaticUpdate = false }

            textView.editorMode = mode
            lastMode = mode
            lastScriptID = scriptID
            lastSyncedMarkdown = markdown

            let attributed: NSAttributedString
            switch mode {
            case .wysiwyg:
                attributed = buildWYSIWYGAttributedString(from: markdown)
            case .markdownSource:
                attributed = buildSourceAttributedString(from: markdown)
            }

            storage.setAttributedString(attributed)
            textView.typingAttributes = defaultTypingAttributes

            if preserveSelection {
                let maxLoc = storage.length
                let loc = min(oldSelection.location, maxLoc)
                let len = min(oldSelection.length, max(0, maxLoc - loc))
                textView.setSelectedRange(NSRange(location: loc, length: len))
            } else {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView else { return }
            // Never interrupt active IME (Pinyin / Japanese / Korean) composition
            guard !textView.hasMarkedText() else { return }
            commitCurrentEditorContent()
        }

        private func commitCurrentEditorContent() {
            guard let textView, let storage = textView.textStorage else { return }
            let serialized: String
            switch lastMode {
            case .wysiwyg:
                serialized = ScriptColorCodec.serializeToMarkdown(from: storage)
            case .markdownSource:
                serialized = storage.string
                rehighlightSourceInPlace()
            }

            lastSyncedMarkdown = serialized
            if parent.markdown != serialized {
                parent.markdown = serialized
            }
        }

        // MARK: - WYSIWYG & Source Attributed Builders

        private func buildWYSIWYGAttributedString(from markdown: String) -> NSAttributedString {
            let runs = ScriptColorCodec.parseStyledRuns(from: markdown)
            let dark = isDarkAppearance
            let output = NSMutableAttributedString()
            let base = defaultTypingAttributes

            for run in runs {
                var attrs = base
                if let fgHex = run.foregroundHex {
                    attrs[.prompterColorHex] = fgHex
                    attrs[.foregroundColor] = ScriptColorCodec.adaptedForegroundColor(hex: fgHex, onDarkBackground: dark)
                }
                if let bgHex = run.backgroundHex {
                    attrs[.prompterHighlightHex] = bgHex
                    attrs[.backgroundColor] = ScriptColorCodec.adaptedHighlightColor(hex: bgHex, onDarkBackground: dark)
                }
                output.append(NSAttributedString(string: run.text, attributes: attrs))
            }
            return output
        }

        private func buildSourceAttributedString(from markdown: String) -> NSAttributedString {
            let output = NSMutableAttributedString(string: markdown, attributes: defaultTypingAttributes)
            applySourceSyntaxHighlighting(to: output)
            return output
        }

        private func rehighlightSourceInPlace() {
            guard lastMode == .markdownSource, let textView, let storage = textView.textStorage else { return }
            let selected = textView.selectedRange()
            isProgrammaticUpdate = true
            storage.beginEditing()
            applySourceSyntaxHighlighting(to: storage)
            storage.endEditing()
            textView.setSelectedRange(selected)
            isProgrammaticUpdate = false
        }

        private func applySourceSyntaxHighlighting(to storage: NSMutableAttributedString) {
            let fullRange = NSRange(location: 0, length: storage.length)
            guard fullRange.length > 0 else { return }

            let dark = isDarkAppearance
            let text = storage.string
            let ns = text as NSString

            storage.setAttributes(defaultTypingAttributes, range: fullRange)

            // Tint heading lines
            var lineStart = 0
            while lineStart < ns.length {
                let lineRange = ns.lineRange(for: NSRange(location: lineStart, length: 0))
                let lineStr = ns.substring(with: lineRange).trimmingCharacters(in: .whitespaces)
                if lineStr.hasPrefix("# ") || lineStr.hasPrefix("## ") || lineStr.hasPrefix("### ") || lineStr.hasPrefix("#### ") {
                    storage.addAttribute(
                        .foregroundColor,
                        value: dark
                            ? NSColor(srgbRed: 0.35, green: 0.87, blue: 0.80, alpha: 1)
                            : NSColor(srgbRed: 0.03, green: 0.47, blue: 0.43, alpha: 1),
                        range: lineRange
                    )
                }
                lineStart = lineRange.location + lineRange.length
            }

            // Walk color tags so inner text displays its real color while tags stay muted
            let matches = Self.sourceTagRegex.matches(in: text, range: fullRange)
            guard !matches.isEmpty else { return }

            var fgStack: [(String, String?)] = []
            var bgStack: [(String, String?)] = []
            var cursor = 0

            func applyActiveTint(to range: NSRange) {
                guard range.length > 0 else { return }
                if let fg = fgStack.reversed().compactMap(\.1).first {
                    storage.addAttribute(
                        .foregroundColor,
                        value: ScriptColorCodec.adaptedForegroundColor(hex: fg, onDarkBackground: dark),
                        range: range
                    )
                }
                if let bg = bgStack.reversed().compactMap(\.1).first {
                    storage.addAttribute(
                        .backgroundColor,
                        value: ScriptColorCodec.adaptedHighlightColor(hex: bg, onDarkBackground: dark),
                        range: range
                    )
                }
            }

            let tagColor = NSColor.tertiaryLabelColor

            for (idx, match) in matches.enumerated() {
                if match.range.location > cursor {
                    applyActiveTint(to: NSRange(location: cursor, length: match.range.location - cursor))
                }

                let token = ns.substring(with: match.range)
                let lower = token.lowercased()
                storage.addAttribute(.foregroundColor, value: tagColor, range: match.range)

                if lower == "==" {
                    if let openIdx = bgStack.lastIndex(where: { $0.0 == "==" }) {
                        bgStack.remove(at: openIdx)
                    } else {
                        let hasClosing = matches[(idx + 1)...].contains { next in
                            guard ns.substring(with: next.range) == "==" else { return false }
                            let between = ns.substring(with: NSRange(
                                location: match.range.location + match.range.length,
                                length: next.range.location - (match.range.location + match.range.length)
                            ))
                            return !between.contains("\n")
                        }
                        if hasClosing {
                            bgStack.append(("==", ScriptColorPreset.defaultHighlightHex))
                        }
                    }
                } else if lower.hasPrefix("<span") {
                    let parsed = ScriptColorCodec.parseStyledRuns(from: token + "x</span>").first
                    fgStack.append(("span", parsed?.foregroundHex))
                    bgStack.append(("span", parsed?.backgroundHex))
                } else if lower == "</span>" {
                    if let i = fgStack.lastIndex(where: { $0.0 == "span" }) { fgStack.remove(at: i) }
                    if let i = bgStack.lastIndex(where: { $0.0 == "span" }) { bgStack.remove(at: i) }
                } else if lower.hasPrefix("<font") {
                    let parsed = ScriptColorCodec.parseStyledRuns(from: token + "x</font>").first
                    fgStack.append(("font", parsed?.foregroundHex))
                } else if lower == "</font>" {
                    if let i = fgStack.lastIndex(where: { $0.0 == "font" }) { fgStack.remove(at: i) }
                } else if lower.hasPrefix("<mark") {
                    let parsed = ScriptColorCodec.parseStyledRuns(from: token + "x</mark>").first
                    fgStack.append(("mark", parsed?.foregroundHex))
                    bgStack.append(("mark", parsed?.backgroundHex ?? ScriptColorPreset.defaultHighlightHex))
                } else if lower == "</mark>" {
                    if let i = fgStack.lastIndex(where: { $0.0 == "mark" }) { fgStack.remove(at: i) }
                    if let i = bgStack.lastIndex(where: { $0.0 == "mark" }) { bgStack.remove(at: i) }
                }

                cursor = match.range.location + match.range.length
            }

            if cursor < ns.length {
                applyActiveTint(to: NSRange(location: cursor, length: ns.length - cursor))
            }
        }

        func refreshVisualColorsForAppearance() {
            guard let textView, let storage = textView.textStorage else { return }
            let dark = isDarkAppearance

            if lastMode == .markdownSource {
                rehighlightSourceInPlace()
                return
            }

            let fullRange = NSRange(location: 0, length: storage.length)
            guard fullRange.length > 0 else { return }

            isProgrammaticUpdate = true
            storage.beginEditing()
            storage.enumerateAttributes(in: fullRange) { attrs, range, _ in
                if let fgHex = attrs[.prompterColorHex] as? String {
                    storage.addAttribute(
                        .foregroundColor,
                        value: ScriptColorCodec.adaptedForegroundColor(hex: fgHex, onDarkBackground: dark),
                        range: range
                    )
                } else {
                    storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range)
                }

                if let bgHex = attrs[.prompterHighlightHex] as? String {
                    storage.addAttribute(
                        .backgroundColor,
                        value: ScriptColorCodec.adaptedHighlightColor(hex: bgHex, onDarkBackground: dark),
                        range: range
                    )
                }
            }
            storage.endEditing()
            isProgrammaticUpdate = false
        }

        // MARK: - Smart Paste (Preserves Intentional Word/Web Colors in WYSIWYG Mode)

        func handleSmartPaste(_ pasted: NSAttributedString) {
            guard let textView else { return }
            let dark = isDarkAppearance
            let clean = NSMutableAttributedString()
            let ns = pasted.string as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            pasted.enumerateAttributes(in: fullRange) { attrs, subRange, _ in
                let raw = ns.substring(with: subRange)
                    .replacingOccurrences(of: "\u{FFFC}", with: "")
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                    .replacingOccurrences(of: "\u{000B}", with: "\n")
                guard !raw.isEmpty else { return }

                var normalized = defaultTypingAttributes
                if let fg = attrs[.foregroundColor] as? NSColor,
                   ScriptColorCodec.isIntentionalAccentColor(fg),
                   let hex = ScriptColorCodec.hexString(from: fg)
                {
                    normalized[.prompterColorHex] = hex
                    normalized[.foregroundColor] = ScriptColorCodec.adaptedForegroundColor(hex: hex, onDarkBackground: dark)
                }
                if let bg = attrs[.backgroundColor] as? NSColor,
                   ScriptColorCodec.isIntentionalHighlightColor(bg),
                   let hex = ScriptColorCodec.hexString(from: bg)
                {
                    normalized[.prompterHighlightHex] = hex
                    normalized[.backgroundColor] = ScriptColorCodec.adaptedHighlightColor(hex: hex, onDarkBackground: dark)
                }
                clean.append(NSAttributedString(string: raw, attributes: normalized))
            }

            let targetRange = textView.selectedRange()
            if textView.shouldChangeText(in: targetRange, replacementString: clean.string) {
                textView.textStorage?.replaceCharacters(in: targetRange, with: clean)
                textView.didChangeText()
                let end = targetRange.location + clean.length
                textView.setSelectedRange(NSRange(location: end, length: 0))
                textView.typingAttributes = defaultTypingAttributes
            }
        }

        // MARK: - Toolbar Color & Markup Commands

        func applyTextColor(hex: String) {
            guard let textView, let storage = textView.textStorage else { return }
            guard let normalized = ScriptColorCodec.normalizeColorString(hex) else { return }
            let range = textView.selectedRange()

            switch lastMode {
            case .wysiwyg:
                let visual = ScriptColorCodec.adaptedForegroundColor(hex: normalized, onDarkBackground: isDarkAppearance)
                if range.length > 0 {
                    applyWYSIWYGAttributeChange(in: range) {
                        storage.addAttribute(.prompterColorHex, value: normalized, range: range)
                        storage.addAttribute(.foregroundColor, value: visual, range: range)
                    }
                } else {
                    var attrs = textView.typingAttributes
                    attrs[.prompterColorHex] = normalized
                    attrs[.foregroundColor] = visual
                    textView.typingAttributes = attrs
                    textView.window?.makeFirstResponder(textView)
                }

            case .markdownSource:
                if range.length > 0 {
                    let selectedText = (storage.string as NSString).substring(with: range)
                    let stripped = ScriptColorCodec.stripColorTags(from: selectedText)
                    let replacement = ScriptColorCodec.wrapSegment(stripped, foregroundHex: normalized, backgroundHex: nil)
                    replaceRangeWithUndo(range, with: replacement, selectResult: true)
                } else {
                    let placeholder = "标注文字"
                    let replacement = "<span style=\"color:\(normalized)\">\(placeholder)</span>"
                    let prefixLen = ("<span style=\"color:\(normalized)\">" as NSString).length
                    replaceRangeWithUndo(
                        range,
                        with: replacement,
                        customSelection: NSRange(location: range.location + prefixLen, length: (placeholder as NSString).length)
                    )
                }
            }
        }

        func toggleHighlight(hex: String) {
            guard let textView, let storage = textView.textStorage else { return }
            guard let normalized = ScriptColorCodec.normalizeColorString(hex) else { return }
            let range = textView.selectedRange()

            switch lastMode {
            case .wysiwyg:
                let visual = ScriptColorCodec.adaptedHighlightColor(hex: normalized, onDarkBackground: isDarkAppearance)
                if range.length > 0 {
                    var allHighlighted = true
                    storage.enumerateAttribute(.prompterHighlightHex, in: range) { value, _, stop in
                        if value == nil {
                            allHighlighted = false
                            stop.pointee = true
                        }
                    }
                    applyWYSIWYGAttributeChange(in: range) {
                        if allHighlighted {
                            storage.removeAttribute(.prompterHighlightHex, range: range)
                            storage.removeAttribute(.backgroundColor, range: range)
                        } else {
                            storage.addAttribute(.prompterHighlightHex, value: normalized, range: range)
                            storage.addAttribute(.backgroundColor, value: visual, range: range)
                        }
                    }
                } else {
                    var attrs = textView.typingAttributes
                    if attrs[.prompterHighlightHex] != nil {
                        attrs.removeValue(forKey: .prompterHighlightHex)
                        attrs.removeValue(forKey: .backgroundColor)
                    } else {
                        attrs[.prompterHighlightHex] = normalized
                        attrs[.backgroundColor] = visual
                    }
                    textView.typingAttributes = attrs
                    textView.window?.makeFirstResponder(textView)
                }

            case .markdownSource:
                if range.length > 0 {
                    let selectedText = (storage.string as NSString).substring(with: range)
                    let trimmed = selectedText.trimmingCharacters(in: .whitespaces)
                    if trimmed.lowercased().hasPrefix("<mark>") && trimmed.lowercased().hasSuffix("</mark>") {
                        let inner = String(trimmed.dropFirst(6).dropLast(7))
                        replaceRangeWithUndo(range, with: inner, selectResult: true)
                    } else if trimmed.hasPrefix("==") && trimmed.hasSuffix("==") && trimmed.count > 4 {
                        let inner = String(trimmed.dropFirst(2).dropLast(2))
                        replaceRangeWithUndo(range, with: inner, selectResult: true)
                    } else {
                        replaceRangeWithUndo(range, with: "<mark>\(selectedText)</mark>", selectResult: true)
                    }
                } else {
                    let placeholder = "高亮文字"
                    let replacement = "<mark>\(placeholder)</mark>"
                    replaceRangeWithUndo(
                        range,
                        with: replacement,
                        customSelection: NSRange(location: range.location + 6, length: (placeholder as NSString).length)
                    )
                }
            }
        }

        func clearColor() {
            guard let textView, let storage = textView.textStorage else { return }
            let range = textView.selectedRange()

            switch lastMode {
            case .wysiwyg:
                if range.length > 0 {
                    applyWYSIWYGAttributeChange(in: range) {
                        storage.removeAttribute(.prompterColorHex, range: range)
                        storage.removeAttribute(.prompterHighlightHex, range: range)
                        storage.removeAttribute(.backgroundColor, range: range)
                        storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range)
                    }
                }
                textView.typingAttributes = defaultTypingAttributes
                textView.window?.makeFirstResponder(textView)

            case .markdownSource:
                if range.length > 0 {
                    let selectedText = (storage.string as NSString).substring(with: range)
                    let stripped = ScriptColorCodec.stripColorTags(from: selectedText)
                    if stripped != selectedText {
                        replaceRangeWithUndo(range, with: stripped, selectResult: true)
                    }
                } else {
                    // If cursor is on a line with color tags, strip color tags on that line cleanly
                    let ns = storage.string as NSString
                    let lineRange = ns.lineRange(for: range)
                    let lineText = ns.substring(with: lineRange)
                    let stripped = ScriptColorCodec.stripColorTags(from: lineText)
                    if stripped != lineText {
                        replaceRangeWithUndo(lineRange, with: stripped, selectResult: false)
                    }
                }
            }
        }

        func insertBlockSnippet(_ snippet: String, selectToken: String?) {
            guard let textView, let storage = textView.textStorage else { return }
            let range = textView.selectedRange()
            let ns = storage.string as NSString
            let needsLeadingNewline = range.location > 0 && ns.character(at: range.location - 1) != 10
            let prefix = needsLeadingNewline ? "\n" : ""
            let suffix = "\n"
            let full = prefix + snippet + suffix

            if let selectToken, let tokenRange = (full as NSString).range(of: selectToken).toOptional {
                let targetSel = NSRange(location: range.location + tokenRange.location, length: tokenRange.length)
                replaceRangeWithUndo(range, with: full, customSelection: targetSel)
            } else {
                let end = range.location + (full as NSString).length
                replaceRangeWithUndo(range, with: full, customSelection: NSRange(location: end, length: 0))
            }
        }

        func insertInlineOrWrap(prefix: String, suffix: String, placeholder: String) {
            guard let textView, let storage = textView.textStorage else { return }
            let range = textView.selectedRange()
            let prefixLen = (prefix as NSString).length

            if range.length > 0 {
                let selected = (storage.string as NSString).substring(with: range)
                let wrapped = prefix + selected + suffix
                let innerSel = NSRange(location: range.location + prefixLen, length: (selected as NSString).length)
                replaceRangeWithUndo(range, with: wrapped, customSelection: innerSel)
            } else {
                let inserted = prefix + placeholder + suffix
                let innerSel = NSRange(location: range.location + prefixLen, length: (placeholder as NSString).length)
                replaceRangeWithUndo(range, with: inserted, customSelection: innerSel)
            }
        }

        // MARK: - Undoable Mutation Helpers

        private func applyWYSIWYGAttributeChange(in range: NSRange, mutate: () -> Void) {
            guard let textView, let storage = textView.textStorage else { return }
            let previousSnapshot = storage.attributedSubstring(from: range).copy() as! NSAttributedString

            isProgrammaticUpdate = true
            storage.beginEditing()
            mutate()
            storage.endEditing()
            isProgrammaticUpdate = false

            registerColorUndo(range: range, previous: previousSnapshot)
            commitCurrentEditorContent()
            textView.window?.makeFirstResponder(textView)
        }

        private func registerColorUndo(range: NSRange, previous: NSAttributedString) {
            guard let textView, let undoManager = textView.undoManager else { return }
            undoManager.registerUndo(withTarget: self) { coordinator in
                guard let storage = coordinator.textView?.textStorage,
                      range.location + range.length <= storage.length
                else { return }
                let current = storage.attributedSubstring(from: range).copy() as! NSAttributedString
                coordinator.isProgrammaticUpdate = true
                storage.beginEditing()
                storage.replaceCharacters(in: range, with: previous)
                storage.endEditing()
                coordinator.isProgrammaticUpdate = false
                coordinator.registerColorUndo(range: range, previous: current)
                coordinator.commitCurrentEditorContent()
            }
            undoManager.setActionName("标注颜色")
        }

        private func replaceRangeWithUndo(
            _ range: NSRange,
            with replacement: String,
            selectResult: Bool = false,
            customSelection: NSRange? = nil
        ) {
            guard let textView, let storage = textView.textStorage else { return }
            textView.window?.makeFirstResponder(textView)
            if textView.shouldChangeText(in: range, replacementString: replacement) {
                let attr = NSAttributedString(string: replacement, attributes: defaultTypingAttributes)
                storage.replaceCharacters(in: range, with: attr)
                textView.didChangeText()

                if let customSelection {
                    textView.setSelectedRange(customSelection)
                } else if selectResult {
                    textView.setSelectedRange(NSRange(location: range.location, length: (replacement as NSString).length))
                } else {
                    let end = range.location + (replacement as NSString).length
                    textView.setSelectedRange(NSRange(location: end, length: 0))
                }
            }
        }
    }
}

private extension NSRange {
    var toOptional: NSRange? {
        location == NSNotFound ? nil : self
    }
}
