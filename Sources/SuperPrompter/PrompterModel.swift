import AppKit
import Foundation
import SuperPrompterCore
import UniformTypeIdentifiers

@MainActor
final class PrompterModel: ObservableObject {
    @Published var scripts: [ScriptItem]
    @Published var selectedScriptID: UUID
    @Published var settings: PrompterSettings {
        didSet {
            var clamped = settings
            clamped.clamp()
            if clamped != settings {
                settings = clamped
                return
            }
            settings.save()
            voiceGate.sensitivity = settings.voiceSensitivity
            if !settings.voiceActivated {
                isTestingVoice = false
            }
            recalculateMetrics()
            syncPanel(scriptChanged: false)
            refreshVoiceGate()
            onStatusUpdate?()
        }
    }
    @Published var searchQuery: String = ""
    @Published private(set) var panelState = PromptPanelSnapshot()
    @Published private(set) var metrics = ScriptMetrics.empty
    @Published private(set) var voiceLevel: Double = 0
    @Published private(set) var voiceSpeaking: Bool = false
    @Published private(set) var voiceStatus: VoiceGateStatus = .idle
    @Published var isTestingVoice: Bool = false {
        didSet { refreshVoiceGate() }
    }
    @Published var alertTitle: String?
    @Published var alertMessage: String?

    weak var editorWindow: NSWindow?
    var onStatusUpdate: (() -> Void)?

    private let store: ScriptStore
    private let voiceGate = VoiceGate()
    private var saveWorkItem: DispatchWorkItem?
    private var panelStorage: PromptPanel?

    private var panel: PromptPanel {
        if let existing = panelStorage {
            return existing
        }
        let created = PromptPanel(callbacks: PromptPanel.Callbacks(
            onStateChange: { [weak self] in
                self?.readPanelState()
            },
            onAdjustSpeed: { [weak self] delta in
                self?.adjustSpeed(by: delta)
            },
            onAdjustFontSize: { [weak self] delta in
                self?.adjustFontSize(by: delta)
            },
            onToggleMirrorHorizontal: { [weak self] in
                self?.toggleMirrorHorizontal()
            },
            onToggleClickThrough: { [weak self] in
                self?.toggleClickThrough()
            }
        ))
        panelStorage = created
        return created
    }

    init(store: ScriptStore = ScriptStore()) {
        self.store = store
        let snapshot = store.load()
        let loadedScripts = snapshot.scripts.isEmpty ? [ScriptItem()] : snapshot.scripts
        self.scripts = loadedScripts
        self.selectedScriptID = snapshot.selectedScriptID ?? loadedScripts[0].id
        self.settings = PrompterSettings.load()

        voiceGate.sensitivity = settings.voiceSensitivity
        voiceGate.onUpdate = { [weak self] level, isSpeaking, status in
            guard let self else { return }
            self.voiceLevel = level
            self.voiceSpeaking = isSpeaking
            self.voiceStatus = status
            self.panelStorage?.updateVoiceState(level: level, isSpeaking: isSpeaking)
            if case .permissionDenied = status, self.isTestingVoice {
                self.isTestingVoice = false
            }
        }

        recalculateMetrics()
    }

    // MARK: - Current Script Accessors

    var selectedIndex: Int {
        scripts.firstIndex(where: { $0.id == selectedScriptID }) ?? 0
    }

    var currentScript: ScriptItem {
        scripts.indices.contains(selectedIndex) ? scripts[selectedIndex] : ScriptItem()
    }

    var currentTitle: String {
        get { currentScript.title }
        set {
            guard scripts.indices.contains(selectedIndex) else { return }
            guard scripts[selectedIndex].title != newValue else { return }
            scripts[selectedIndex].title = newValue
            scripts[selectedIndex].updatedAt = Date()
            scheduleSave()
        }
    }

    var currentContent: String {
        get { currentScript.content }
        set {
            guard scripts.indices.contains(selectedIndex) else { return }
            guard scripts[selectedIndex].content != newValue else { return }
            scripts[selectedIndex].content = newValue
            scripts[selectedIndex].updatedAt = Date()
            recalculateMetrics()
            syncPanel(scriptChanged: false)
            scheduleSave()
        }
    }

    var hasScript: Bool {
        currentScript.hasSpeakableContent
    }

    var filteredScripts: [ScriptItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching: [ScriptItem]
        if query.isEmpty {
            matching = scripts
        } else {
            matching = scripts.filter {
                $0.displayTitle.localizedCaseInsensitiveContains(query)
                    || $0.content.localizedCaseInsensitiveContains(query)
            }
        }
        return matching.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    // MARK: - Synchronization

    func syncAll() {
        applyEditorWindowSharing()
        recalculateMetrics()
        syncPanel(scriptChanged: false)
        refreshVoiceGate()
    }

    func flushPendingSave() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        persistScriptsNow()
    }

    private func applyEditorWindowSharing() {
        guard let editorWindow else { return }
        let target: NSWindow.SharingType = settings.excludeFromCapture ? .none : .readOnly
        if editorWindow.sharingType != target {
            editorWindow.sharingType = target
        }
    }

    private func syncPanel(scriptChanged: Bool) {
        applyEditorWindowSharing()
        panel.update(text: currentContent, settings: settings, scriptChanged: scriptChanged)
        readPanelState()
    }

    private func readPanelState() {
        guard let panel = panelStorage else { return }
        let next = panel.snapshot
        if panelState != next {
            panelState = next
            refreshVoiceGate()
            onStatusUpdate?()
        }
    }

    private func recalculateMetrics() {
        metrics = ScriptMetrics.analyze(currentContent, parseMarkup: settings.parseMarkup)
    }

    private func refreshVoiceGate() {
        let shouldListen = settings.voiceActivated && (panelState.isPlaying || isTestingVoice)
        if shouldListen {
            voiceGate.start()
        } else {
            voiceGate.stop()
        }
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistScriptsNow()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func persistScriptsNow() {
        store.save(ScriptLibrarySnapshot(scripts: scripts, selectedScriptID: selectedScriptID))
    }

    // MARK: - Script Library Actions

    func selectScript(id: UUID) {
        guard id != selectedScriptID, scripts.contains(where: { $0.id == id }) else { return }
        selectedScriptID = id
        recalculateMetrics()
        syncPanel(scriptChanged: true)
        persistScriptsNow()
    }

    func createScript(title: String = "新稿件", content: String = "") {
        let item = ScriptItem(title: title, content: content)
        scripts.insert(item, at: 0)
        selectedScriptID = item.id
        recalculateMetrics()
        syncPanel(scriptChanged: true)
        persistScriptsNow()
    }

    func duplicateScript(id: UUID) {
        guard let source = scripts.first(where: { $0.id == id }) else { return }
        let copy = ScriptItem(
            title: "\(source.displayTitle) 副本",
            content: source.content,
            isPinned: false
        )
        scripts.insert(copy, at: 0)
        selectedScriptID = copy.id
        recalculateMetrics()
        syncPanel(scriptChanged: true)
        persistScriptsNow()
    }

    func togglePin(id: UUID) {
        guard let idx = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[idx].isPinned.toggle()
        persistScriptsNow()
    }

    func deleteScript(id: UUID) {
        guard let idx = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts.remove(at: idx)
        if scripts.isEmpty {
            let blank = ScriptItem(title: "未命名稿件", content: "")
            scripts = [blank]
            selectedScriptID = blank.id
        } else if selectedScriptID == id {
            let nextIdx = min(idx, scripts.count - 1)
            selectedScriptID = scripts[nextIdx].id
        }
        recalculateMetrics()
        syncPanel(scriptChanged: true)
        persistScriptsNow()
    }

    // MARK: - Text Helpers

    func appendSnippet(_ snippet: String) {
        let prefix: String
        if currentContent.isEmpty || currentContent.hasSuffix("\n") {
            prefix = ""
        } else {
            prefix = "\n"
        }
        currentContent += prefix + snippet
    }

    func cleanWhitespace() {
        let cleaned = ScriptFormatter.cleanWhitespace(currentContent)
        if cleaned != currentContent {
            currentContent = cleaned
        }
    }

    // MARK: - Import & Export

    func openScriptDialog() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = ScriptImporter.allowedContentTypes
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = true
        picker.prompt = "导入"
        picker.message = "支持 Word (.docx / .doc)、Markdown (.md / .markdown)、TXT 与 RTF 稿件"
        guard picker.runModal() == .OK, !picker.urls.isEmpty else { return }
        importFromURLs(picker.urls)
    }

    func importFromURL(_ url: URL) {
        importFromURLs([url])
    }

    func importFromURLs(_ urls: [URL]) {
        var failures: [String] = []
        for url in urls {
            do {
                let imported = try ScriptImporter.importScript(from: url)
                if !hasScript && (currentScript.title == "未命名稿件" || currentScript.title == "新稿件") {
                    currentTitle = imported.title
                    currentContent = imported.content
                    persistScriptsNow()
                } else {
                    createScript(title: imported.title, content: imported.content)
                }
            } catch {
                failures.append("\(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            alertTitle = "导入失败"
            alertMessage = failures.joined(separator: "\n")
        }
    }

    func exportCurrentScriptDialog(id: UUID? = nil) {
        let target: ScriptItem
        if let id, let found = scripts.first(where: { $0.id == id }) {
            target = found
        } else {
            target = currentScript
        }

        let panel = NSSavePanel()
        var types: [UTType] = []
        if let md = UTType(filenameExtension: "md") {
            types.append(md)
        }
        types.append(.plainText)
        panel.allowedContentTypes = types
        let hasMarkdownHeadings = ScriptMetrics.analyze(target.content, parseMarkup: true).cueCount > 0
        let defaultExt = hasMarkdownHeadings ? "md" : "txt"
        panel.nameFieldStringValue = "\(target.displayTitle).\(defaultExt)"
        panel.prompt = "导出"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try target.content.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            alertTitle = "导出失败"
            alertMessage = "无法写入「\(url.lastPathComponent)」：\(error.localizedDescription)"
        }
    }

    // MARK: - Prompter Playback & Hardware Controls

    func togglePanel() {
        guard hasScript || panelState.isVisible else { return }
        panel.toggleVisibility()
        readPanelState()
    }

    func togglePlayback() {
        guard hasScript else { return }
        if !panel.isVisible { panel.show() }
        panel.togglePlayback()
        readPanelState()
    }

    func reset() {
        panel.reset()
        readPanelState()
    }

    func jumpPreviousCue() {
        guard hasScript else { return }
        if !panel.isVisible { panel.show() }
        panel.jumpPreviousCue()
        readPanelState()
    }

    func jumpNextCue() {
        guard hasScript else { return }
        if !panel.isVisible { panel.show() }
        panel.jumpNextCue()
        readPanelState()
    }

    func jumpToCue(at index: Int) {
        guard hasScript else { return }
        if !panel.isVisible { panel.show() }
        panel.jumpToCue(at: index)
        readPanelState()
    }

    func seek(toProgress ratio: Double) {
        panel.seek(toProgress: ratio)
        readPanelState()
    }

    func snapToCamera() {
        if hasScript && !panel.isVisible {
            panel.show()
        }
        panel.snapToCamera(preserveSize: true)
        readPanelState()
    }

    func adjustSpeed(by delta: Double) {
        settings.speed = (settings.speed + delta).clamped(to: PrompterSettings.speedRange)
    }

    func adjustFontSize(by delta: Double) {
        settings.fontSize = (settings.fontSize + delta).clamped(to: PrompterSettings.fontSizeRange)
    }

    func toggleMirrorHorizontal() {
        settings.mirrorHorizontal.toggle()
    }

    func toggleMirrorVertical() {
        settings.mirrorVertical.toggle()
    }

    func toggleClickThrough() {
        settings.clickThrough.toggle()
    }

    func toggleExcludeFromCapture() {
        settings.excludeFromCapture.toggle()
    }

    func toggleVoiceActivated() {
        settings.voiceActivated.toggle()
    }

    func openMicrophonePrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }
}
