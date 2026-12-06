import AppKit
import Foundation
import SuperPrompterCore

private var passed = 0
private var failed = 0

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #fileID, line: UInt = #line) {
    if condition() {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL [\(file):\(line)] \(message)\n", stderr)
    }
}

private func runCase(_ name: String, _ body: () throws -> Void) {
    let beforeFail = failed
    do {
        try body()
    } catch {
        failed += 1
        fputs("FAIL [\(name)] threw error: \(error)\n", stderr)
    }
    if failed == beforeFail {
        print("PASS \(name)")
    }
}

// 1. Bilingual spoken metrics & stage cue filtering
runCase("metricsCountsBilingualSpokenWordsAndExcludesStageCues") {
    let script = """
    # 开场
    【微笑看镜头】
    大家好，欢迎来到 **SuperPrompter Pro** 演示！

    [pause 2s]
    今天我们分享 three key features。
    """

    let parsed = ScriptMetrics.analyze(script, parseMarkup: true)
    expect(parsed.cueCount == 1, "Expected 1 cue, got \(parsed.cueCount)")
    expect(parsed.cjkCharacters == 15, "Expected 15 CJK spoken chars, got \(parsed.cjkCharacters)")
    expect(parsed.latinWords == 5, "Expected 5 Latin words, got \(parsed.latinWords)")
    expect(parsed.effectiveWords == 20, "Expected 20 effective words, got \(parsed.effectiveWords)")
    let speechSec = parsed.estimatedSpeechSeconds(wordsPerMinute: 200)
    expect(speechSec > 5.9 && speechSec < 6.1, "Expected ~6.0s speech duration, got \(speechSec)")

    let raw = ScriptMetrics.analyze(script, parseMarkup: false)
    expect(raw.effectiveWords > parsed.effectiveWords, "Raw mode should include heading/cue text")
}

// 2. Duration formatting
runCase("durationFormatting") {
    expect(ScriptMetrics.formatDuration(0) == "00:00", "0s should be 00:00")
    expect(ScriptMetrics.formatDuration(-5) == "00:00", "negative should be 00:00")
    expect(ScriptMetrics.formatDuration(65) == "01:05", "65s should be 01:05")
    expect(ScriptMetrics.formatDuration(3723) == "1:02:03", "3723s should be 1:02:03")
}

// 3. Script parser cue extraction & markup styling
runCase("scriptParserExtractsCuesAndAppliesMarkupStyling") {
    let script = """
    # 第一章
    【深呼吸】你好 **世界**。
    ---
    ## 第二章
    继续讲解 [微笑]。
    """

    var settings = PrompterSettings()
    settings.theme = .studioDark
    settings.parseMarkup = true

    let rendered = ScriptParser.render(text: script, settings: settings)
    let plain = rendered.attributedString.string as NSString

    expect(rendered.cues.count == 2, "Expected 2 cues, got \(rendered.cues.count)")
    expect(rendered.cues[0].title == "第一章", "First cue title mismatch")
    expect(rendered.cues[0].level == 1, "First cue level mismatch")
    expect(rendered.cues[1].title == "第二章", "Second cue title mismatch")
    expect(rendered.cues[1].level == 2, "Second cue level mismatch")

    for cue in rendered.cues {
        expect(cue.characterLocation >= 0 && cue.characterLocation < plain.length, "Cue offset out of bounds")
        let slice = plain.substring(from: cue.characterLocation)
        expect(slice.contains(cue.title), "Rendered slice should start at cue title")
    }

    expect(!rendered.attributedString.string.contains("**"), "Emphasis markers should be stripped")
    let worldRange = plain.range(of: "世界")
    expect(worldRange.location != NSNotFound, "Expected emphasized word in output")
    let worldColor = rendered.attributedString.attribute(.foregroundColor, at: worldRange.location, effectiveRange: nil) as? NSColor
    expect(worldColor == settings.theme.emphasisColor, "Emphasized word should use theme emphasisColor")

    let cueRange = plain.range(of: "【深呼吸】")
    expect(cueRange.location != NSNotFound, "Expected stage cue in output")
    let cueColor = rendered.attributedString.attribute(.foregroundColor, at: cueRange.location, effectiveRange: nil) as? NSColor
    expect(cueColor == settings.theme.cueColor, "Stage cue should use theme cueColor")

    settings.parseMarkup = false
    let rawRendered = ScriptParser.render(text: script, settings: settings)
    expect(rawRendered.attributedString.string.contains("**世界**"), "Raw mode must preserve literal asterisks")
    expect(rawRendered.cues.count == 2, "Cues should still be detected when parseMarkup is off")
}

// 4. Whitespace cleanup
runCase("cleanWhitespaceNormalizesBlankLinesAndTrailingSpaces") {
    let messy = "第一行   \r\n\r\n\r\n\r\n第二行\t \n\n\n第三行  \n\n"
    let cleaned = ScriptFormatter.cleanWhitespace(messy)
    expect(cleaned == "第一行\n\n第二行\n\n第三行", "Unexpected cleaned output: \(cleaned)")
}

// 5. Settings v1 migration, clamping & click-through reset
runCase("settingsMigrationClampingAndClickThroughReset") {
    let suiteName = "com.youzi.superprompter.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set(64.0, forKey: "fontSize")
    defaults.set(999.0, forKey: "speed")
    defaults.set(0.75, forKey: "opacity")
    defaults.set(false, forKey: "exclude")

    let migrated = PrompterSettings.load(from: defaults)
    expect(migrated.fontSize == 64.0, "v1 fontSize should migrate")
    expect(migrated.speed == PrompterSettings.speedRange.upperBound, "Out-of-bounds speed should clamp")
    expect(migrated.opacity == 0.75, "v1 opacity should migrate")
    expect(!migrated.excludeFromCapture, "v1 exclude should migrate")

    var updated = migrated
    updated.theme = .broadcastYellow
    updated.mirrorHorizontal = true
    updated.countdownSeconds = 5
    updated.clickThrough = true
    updated.save(to: defaults)

    let reloaded = PrompterSettings.load(from: defaults)
    expect(reloaded.theme == .broadcastYellow, "Theme should persist")
    expect(reloaded.mirrorHorizontal, "Mirror horizontal should persist")
    expect(reloaded.countdownSeconds == 5, "Countdown should persist")
    expect(!reloaded.clickThrough, "clickThrough must reset to false on relaunch")
}

// 6. ScriptStore legacy migration & multi-script round-trip
runCase("scriptStoreMigratesLegacyScriptAndPersistsMultipleScripts") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let storageURL = tempDir.appendingPathComponent("scripts.json")
    let suiteName = "com.youzi.superprompter.store.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set("这是旧版本里保存的口播稿件", forKey: "script")

    let store = ScriptStore(storageURL: storageURL, defaults: defaults)
    let firstLoad = store.load()
    expect(firstLoad.scripts.count == 1, "Legacy migration should create 1 script")
    expect(firstLoad.scripts[0].content == "这是旧版本里保存的口播稿件", "Legacy script content mismatch")
    expect(FileManager.default.fileExists(atPath: storageURL.path), "scripts.json should be written")

    let second = ScriptItem(title: "产品发布会", content: "# 开场\n大家好", isPinned: true)
    let updatedSnapshot = ScriptLibrarySnapshot(
        scripts: [second, firstLoad.scripts[0]],
        selectedScriptID: second.id
    )
    store.save(updatedSnapshot)

    let reloaded = store.load()
    expect(reloaded.scripts.count == 2, "Expected 2 persisted scripts")
    expect(reloaded.selectedScriptID == second.id, "Selected script ID should persist")
    expect(reloaded.scripts[0].isPinned, "Pinned flag should persist")
    expect(reloaded.scripts[0].title == "产品发布会", "Title should persist")
}

// 7. Welcome script generation on fresh install
runCase("welcomeScriptCreatedWhenFresh") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let storageURL = tempDir.appendingPathComponent("scripts.json")
    let suiteName = "com.youzi.superprompter.fresh.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = ScriptStore(storageURL: storageURL, defaults: defaults)
    let fresh = store.load()
    expect(fresh.scripts.count == 1, "Fresh install should provide welcome script")
    expect(fresh.scripts[0].hasSpeakableContent, "Welcome script must be speakable")
    let rendered = ScriptParser.render(text: fresh.scripts[0].content, settings: PrompterSettings())
    expect(rendered.cues.count == 3, "Welcome script should demonstrate 3 chapter cues, got \(rendered.cues.count)")
}

// 8. Markdown links, images, lists, blockquotes & h4 cues
runCase("markdownLinksImagesListsAndBlockquotes") {
    let md = """
    # 开场
    请访问 [官方网站](https://example.com/docs) 查看 `Swift` 说明。
    ![封面图](cover.png)
    > 保持眼神直视镜头
    - 第一要点：__清晰表达__
    #### 小结
    【微笑】结束。
    """

    let settings = PrompterSettings()
    let rendered = ScriptParser.render(text: md, settings: settings)
    let text = rendered.attributedString.string

    expect(rendered.cues.count == 2, "Expected 2 cues (# and ####), got \(rendered.cues.count)")
    expect(rendered.cues[1].title == "小结" && rendered.cues[1].level == 4, "Expected level-4 heading cue")
    expect(text.contains("官方网站"), "Markdown link label should remain")
    expect(!text.contains("https://example.com"), "Markdown link URL should be stripped")
    expect(!text.contains("cover.png"), "Markdown image syntax should be omitted")
    expect(!text.contains("`Swift`"), "Inline code backticks should be stripped")
    expect(text.contains("Swift"), "Inline code content should remain")
    expect(text.contains("• 第一要点：清晰表达"), "Bullet list and __bold__ should render cleanly")
    expect(text.contains("“保持眼神直视镜头”"), "Blockquote should render cleanly")

    let metrics = ScriptMetrics.analyze(md, parseMarkup: true)
    // Spoken metrics must not count image filename or URL
    expect(metrics.latinWords == 1, "Expected only 1 Latin spoken word ('Swift'), got \(metrics.latinWords)")
}

// 9. Word (.docx / .doc), RTF, and Markdown (.md / GB18030 / BOM) import
runCase("wordAndMarkdownFileImport") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    // Allowed content types must cover Word & Markdown
    let allowed = ScriptImporter.allowedContentTypes
    expect(!allowed.isEmpty, "allowedContentTypes should not be empty")
    expect(allowed.contains { $0.preferredFilenameExtension == "docx" || $0.identifier == "org.openxmlformats.wordprocessingml.document" }, "Must allow .docx")
    expect(allowed.contains { $0.preferredFilenameExtension == "doc" || $0.identifier == "com.microsoft.word.doc" }, "Must allow .doc")
    expect(allowed.contains { $0.preferredFilenameExtension == "md" || $0.identifier == "net.daringfireball.markdown" }, "Must allow .md")

    // Generate real .docx, .doc, and .rtf files using macOS textutil
    let htmlURL = tempDir.appendingPathComponent("演讲稿.html")
    let html = """
    <html><meta charset="utf-8"><body>
    <p>大家好，这是 Word 提词稿测试。</p>
    <p>第二段支持中文与 English 混排。</p>
    </body></html>
    """
    try html.write(to: htmlURL, atomically: true, encoding: .utf8)

    for (ext, expectedFormat) in [("docx", ImportedFormat.wordDocx), ("doc", ImportedFormat.wordDoc), ("rtf", ImportedFormat.rtf)] {
        let outURL = tempDir.appendingPathComponent("测试文稿.\(ext)")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        proc.arguments = ["-convert", ext, htmlURL.path, "-output", outURL.path]
        try proc.run()
        proc.waitUntilExit()
        expect(proc.terminationStatus == 0, "textutil should create .\(ext)")

        let imported = try MainActor.assumeIsolated {
            try ScriptImporter.importScript(from: outURL)
        }
        expect(imported.format == expectedFormat, "Format mismatch for .\(ext)")
        expect(imported.title == "测试文稿", "Title should strip .\(ext)")
        expect(imported.content.contains("Word 提词稿测试"), ".\(ext) should extract Chinese text")
        expect(imported.content.contains("English 混排"), ".\(ext) should preserve second paragraph")
    }

    // UTF-8 BOM Markdown file (.md)
    let mdURL = tempDir.appendingPathComponent("产品介绍.md")
    let mdContent = "\u{FEFF}# 产品亮点\r\n\r\n欢迎体验 **超级提词器**！\r\n"
    try mdContent.write(to: mdURL, atomically: true, encoding: .utf8)
    let importedMD = try MainActor.assumeIsolated {
        try ScriptImporter.importScript(from: mdURL)
    }
    expect(importedMD.format == .markdown, "Expected markdown format")
    expect(importedMD.title == "产品介绍", "Title mismatch for .md")
    expect(importedMD.content.hasPrefix("# 产品亮点"), "UTF-8 BOM should be stripped cleanly")
    expect(!importedMD.content.contains("\r"), "CRLF should normalize to LF")

    // GB18030 encoded Chinese Markdown file (.markdown)
    let gbURL = tempDir.appendingPathComponent("中文编码.markdown")
    let gbEncoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
    )
    let gbData = "# 直播开场\n各位朋友晚上好！".data(using: gbEncoding)!
    try gbData.write(to: gbURL)
    let importedGB = try MainActor.assumeIsolated {
        try ScriptImporter.importScript(from: gbURL)
    }
    expect(importedGB.format == .markdown, "Expected markdown format for .markdown")
    expect(importedGB.content.contains("各位朋友晚上好"), "GB18030 Chinese text should decode cleanly")
}

print("\nSummary: \(passed) assertions passed, \(failed) failed.")
exit(failed == 0 ? 0 : 1)
