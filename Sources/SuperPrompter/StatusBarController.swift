import AppKit
import SuperPrompterCore

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private unowned let model: PrompterModel
    private let openEditorAction: () -> Void

    init(model: PrompterModel, openEditor: @escaping () -> Void) {
        self.model = model
        self.openEditorAction = openEditor
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        menu.delegate = self
        statusItem.menu = menu
        updateButtonAppearance()
    }

    func updateButtonAppearance() {
        guard let button = statusItem.button else { return }
        let symbolName: String
        let description: String

        if model.settings.clickThrough {
            symbolName = "cursorarrow.rays"
            description = "超级提词器（鼠标穿透中）"
        } else if model.panelState.isPlaying {
            symbolName = "play.rectangle.fill"
            description = "超级提词器（滚动中）"
        } else {
            symbolName = "macwindow.on.rectangle"
            description = "超级提词器"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: description)
        image?.isTemplate = true
        button.image = image
        button.toolTip = description
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        // Live status summary header
        let stateSummary: String
        if model.panelState.countdownRemaining > 0 {
            stateSummary = "倒计时 \(model.panelState.countdownRemaining) 秒…"
        } else if model.panelState.isPlaying {
            let rem = ScriptMetrics.formatDuration(model.panelState.remainingSeconds)
            stateSummary = "滚动中 · 剩余 \(rem) · \(Int(model.settings.speed)) pt/s"
        } else if model.panelState.isVisible {
            stateSummary = "提词窗已显示 · \(Int(model.settings.speed)) pt/s"
        } else {
            stateSummary = "提词窗已隐藏"
        }

        let header = NSMenuItem(title: stateSummary, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if model.settings.clickThrough {
            let notice = NSMenuItem(title: "⚠ 当前处于鼠标穿透模式", action: #selector(toggleClickThrough), keyEquivalent: "")
            notice.target = self
            menu.addItem(notice)
        }

        menu.addItem(.separator())

        addItem(
            title: model.panelState.isVisible ? "隐藏提词窗" : "显示提词窗",
            action: #selector(togglePanel),
            key: "p",
            modifiers: [.command, .option],
            enabled: model.hasScript || model.panelState.isVisible
        )
        addItem(
            title: model.panelState.isPlaying ? "暂停播放" : "开始播放",
            action: #selector(togglePlayback),
            key: "s",
            modifiers: [.command, .option],
            enabled: model.hasScript
        )
        addItem(
            title: "回到开头",
            action: #selector(reset),
            key: "r",
            modifiers: [.command, .option],
            enabled: model.hasScript
        )

        menu.addItem(.separator())

        addItem(title: "上一段 / 回退", action: #selector(prevCue), key: "", enabled: model.hasScript)
        addItem(title: "下一段 / 前进", action: #selector(nextCue), key: "", enabled: model.hasScript)
        addItem(title: "加快速度 (+8)", action: #selector(speedUp), key: "")
        addItem(title: "减慢速度 (-8)", action: #selector(speedDown), key: "")

        menu.addItem(.separator())

        addItem(title: "贴合顶部摄像头居中", action: #selector(snapCamera), key: "")
        addToggleItem(
            title: "水平镜像",
            isOn: model.settings.mirrorHorizontal,
            action: #selector(toggleMirror),
            key: "m",
            modifiers: [.command, .option]
        )
        addToggleItem(
            title: "鼠标穿透模式",
            isOn: model.settings.clickThrough,
            action: #selector(toggleClickThrough),
            key: "l",
            modifiers: [.command, .option]
        )
        addToggleItem(
            title: "声控滚动",
            isOn: model.settings.voiceActivated,
            action: #selector(toggleVoice),
            key: ""
        )
        addToggleItem(
            title: "排除屏幕采集（录屏隐身）",
            isOn: model.settings.excludeFromCapture,
            action: #selector(toggleExclude),
            key: ""
        )

        menu.addItem(.separator())

        addItem(title: "打开稿件编辑器", action: #selector(openEditor), key: "")
        let quitItem = menu.addItem(withTitle: "退出超级提词器", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
    }

    private func addItem(
        title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = [],
        enabled: Bool = true
    ) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
        item.isEnabled = enabled
    }

    private func addToggleItem(
        title: String,
        isOn: Bool,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = []
    ) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
        item.state = isOn ? .on : .off
    }

    @objc private func togglePanel() { model.togglePanel() }
    @objc private func togglePlayback() { model.togglePlayback() }
    @objc private func reset() { model.reset() }
    @objc private func prevCue() { model.jumpPreviousCue() }
    @objc private func nextCue() { model.jumpNextCue() }
    @objc private func speedUp() { model.adjustSpeed(by: 8) }
    @objc private func speedDown() { model.adjustSpeed(by: -8) }
    @objc private func snapCamera() { model.snapToCamera() }
    @objc private func toggleMirror() { model.toggleMirrorHorizontal() }
    @objc private func toggleClickThrough() { model.toggleClickThrough() }
    @objc private func toggleVoice() { model.toggleVoiceActivated() }
    @objc private func toggleExclude() { model.toggleExcludeFromCapture() }
    @objc private func openEditor() { openEditorAction() }
}
