import AppKit
import SuperPrompterCore
import SwiftUI
import UniformTypeIdentifiers

private enum InspectorTab: String, CaseIterable, Identifiable {
    case display = "显示"
    case playback = "播放"
    case device = "设备"

    var id: String { rawValue }
}

struct EditorView: View {
    @ObservedObject var model: PrompterModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var showSidebar = true
    @State private var showInspector = true
    @State private var inspectorTab: InspectorTab = .display
    @State private var editorMode: ScriptEditorMode = .wysiwyg
    @State private var isDropTargeted = false
    @StateObject private var editorController = ScriptEditorController()

    private let accent = Color(red: 0.04, green: 0.56, blue: 0.50)

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                if showSidebar {
                    scriptSidebar
                        .frame(width: 224)
                    Divider()
                }
                editorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showInspector {
                    Divider()
                    inspectorPane
                        .frame(width: 282)
                }
            }
            Divider()
            footer
        }
        .frame(minWidth: 840, minHeight: 540)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
        .alert(model.alertTitle ?? "提示", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.alertTitle = nil } }
        )) {
            Button("好", role: .cancel) {
                model.alertMessage = nil
                model.alertTitle = nil
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    // MARK: - Top Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showSidebar.toggle() }
            } label: {
                Image(systemName: "sidebar.left")
            }
            .help(showSidebar ? "隐藏稿件库" : "显示稿件库")

            Button(action: model.openScriptDialog) {
                Label("导入", systemImage: "doc.badge.plus")
            }
            .help("导入 Word (.docx / .doc)、Markdown (.md)、.txt / .rtf 稿件")

            Button {
                model.exportCurrentScriptDialog()
            } label: {
                Label("导出", systemImage: "square.and.arrow.up")
            }
            .disabled(!model.hasScript)
            .help("导出当前稿件")

            Spacer()

            HStack(spacing: 6) {
                Button(action: model.reset) {
                    Image(systemName: "backward.end")
                        .frame(width: 18)
                }
                .help("回到开头 (⌥⌘R)")
                .disabled(!model.hasScript)

                Button(action: model.jumpPreviousCue) {
                    Image(systemName: "backward.frame")
                        .frame(width: 18)
                }
                .help("上一段 / 回退 (⌥⌘←)")
                .disabled(!model.hasScript)

                Button(action: model.togglePlayback) {
                    Label(playButtonLabel, systemImage: playButtonSymbol)
                        .frame(minWidth: 64)
                }
                .disabled(!model.hasScript)
                .help("播放或暂停 (⌥⌘S)")

                Button(action: model.jumpNextCue) {
                    Image(systemName: "forward.frame")
                        .frame(width: 18)
                }
                .help("下一段 / 前进 (⌥⌘→)")
                .disabled(!model.hasScript)
            }

            Button(action: model.togglePanel) {
                Label(model.panelState.isVisible ? "隐藏提词窗" : "显示提词窗", systemImage: "macwindow.on.rectangle")
                    .frame(minWidth: 92)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.hasScript && !model.panelState.isVisible)
            .help("显示或隐藏提词窗 (⌥⌘P)")

            Button {
                withAnimation(.easeInOut(duration: 0.16)) { showInspector.toggle() }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .help(showInspector ? "隐藏右侧设置" : "显示右侧设置")
        }
        .controlSize(.regular)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var playButtonLabel: String {
        if model.panelState.countdownRemaining > 0 {
            return "倒计时 \(model.panelState.countdownRemaining)"
        }
        return model.panelState.isPlaying ? "暂停" : "播放"
    }

    private var playButtonSymbol: String {
        if model.panelState.countdownRemaining > 0 {
            return "timer"
        }
        return model.panelState.isPlaying ? "pause.fill" : "play.fill"
    }

    // MARK: - Left Script Library Sidebar

    private var scriptSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("搜索稿件", text: $model.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !model.searchQuery.isEmpty {
                        Button {
                            model.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))

                Button {
                    model.createScript()
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建稿件 (⌘N)")
            }
            .padding(10)

            Divider()

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(model.filteredScripts) { item in
                        scriptRow(item)
                    }
                }
                .padding(8)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(colorScheme == .dark ? 0.36 : 0.48))
    }

    private func scriptRow(_ item: ScriptItem) -> some View {
        let isSelected = item.id == model.selectedScriptID
        let itemMetrics = ScriptMetrics.analyze(item.content, parseMarkup: model.settings.parseMarkup)
        let est = ScriptMetrics.formatDuration(itemMetrics.estimatedSpeechSeconds())

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(accent)
                }
                Text(item.displayTitle)
                    .font(.callout.weight(isSelected ? .semibold : .medium))
                    .lineLimit(1)
                Spacer()
            }
            Text(item.previewLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text("\(itemMetrics.effectiveWords) 字/词")
                Text("·")
                Text(est)
                Spacer()
                Text(Self.shortDateFormatter.string(from: item.updatedAt))
            }
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? accent.opacity(colorScheme == .dark ? 0.24 : 0.14) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(isSelected ? accent.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectScript(id: item.id)
        }
        .contextMenu {
            Button(item.isPinned ? "取消置顶" : "置顶稿件") {
                model.togglePin(id: item.id)
            }
            Button("复制稿件") {
                model.duplicateScript(id: item.id)
            }
            Button("导出稿件…") {
                model.exportCurrentScriptDialog(id: item.id)
            }
            Divider()
            Button("删除稿件", role: .destructive) {
                model.deleteScript(id: item.id)
            }
        }
    }

    // MARK: - Center Script Editor Pane

    private var editorPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("稿件标题", text: Binding(
                    get: { model.currentTitle },
                    set: { model.currentTitle = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.title3.weight(.semibold))

                Spacer()

                if !model.panelState.cues.isEmpty {
                    Menu {
                        ForEach(Array(model.panelState.cues.enumerated()), id: \.element.id) { index, cue in
                            Button {
                                model.jumpToCue(at: index)
                            } label: {
                                let prefix = cue.level > 1 ? "  · " : ""
                                Text("\(prefix)\(cue.title)")
                            }
                        }
                    } label: {
                        Label("章节 (\(model.panelState.cues.count))", systemImage: "list.bullet.indent")
                            .font(.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            // Quick Formatting, Color Highlight & Editor Mode Bar
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    quickInsertButton("章节", symbol: "number", help: "在光标处插入章节标记 (# 标题)") {
                        editorController.insertChapter()
                    }
                    quickInsertButton("提示", symbol: "sparkles", help: "插入或包裹非口播动作提示 【...】") {
                        editorController.insertStageCue()
                    }
                    quickInsertButton("重点", symbol: "bold", help: "插入或包裹高亮强调 **...**") {
                        editorController.wrapEmphasis()
                    }
                    quickInsertButton("分隔线", symbol: "minus", help: "插入视觉分隔线 ---") {
                        editorController.insertDivider()
                    }

                    Spacer()

                    Picker("编辑视图", selection: $editorMode) {
                        ForEach(ScriptEditorMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 152)
                    .help("在所见即所得与标准 Markdown 源码之间随时切换")

                    Button {
                        model.cleanWhitespace()
                    } label: {
                        Label("整理空行", systemImage: "text.alignleft")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!model.hasScript)
                    .help("清理多余空行与行尾空格")
                }

                // Multi-Color Text & Highlight Swatch Strip
                HStack(spacing: 8) {
                    Text("标色")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        ForEach(ScriptColorPreset.all) { preset in
                            colorSwatchButton(preset)
                        }
                    }

                    Divider()
                        .frame(height: 14)

                    Button {
                        editorController.toggleHighlight()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "highlighter")
                                .font(.system(size: 11))
                            Text("高亮")
                                .font(.caption)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(.yellow)
                    .help("为选中文字添加或取消荧光高亮 (<mark>)")

                    Button {
                        editorController.clearColor()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "eraser")
                                .font(.system(size: 11))
                            Text("清除颜色")
                                .font(.caption)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("清除选中文字的颜色与高亮标记")

                    Spacer()

                    Text(editorMode == .wysiwyg ? "底层自动保存为标准 Markdown 颜色标签" : "直接编辑 <span style=\"color:...\"> / <mark> / ==高亮==")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            // Dual-Mode WYSIWYG / Markdown Source Editor Surface
            ZStack(alignment: .topLeading) {
                ScriptRichTextEditor(
                    markdown: Binding(
                        get: { model.currentContent },
                        set: { model.currentContent = $0 }
                    ),
                    scriptID: model.selectedScriptID,
                    mode: editorMode,
                    controller: editorController
                )
                .accessibilityLabel("稿件正文")

                if model.currentContent.isEmpty {
                    Text("在这里输入、粘贴稿件，或直接拖入 Word (.docx / .doc)、Markdown (.md)、.txt / .rtf 文件…\n\n小提示：选中任意文字点击上方圆点即可直接标色；底层自动保留标准 Markdown 颜色标签，提词窗同步变色。")
                        .font(.system(size: 15.5))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 9)
                        .padding(.top, 6)
                        .allowsHitTesting(false)
                }
            }
            .padding(10)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(
                        isDropTargeted ? accent : Color(nsColor: .separatorColor).opacity(0.55),
                        lineWidth: isDropTargeted ? 2 : 1
                    )
            )

            // Live Metrics Strip
            HStack(spacing: 14) {
                metricBadge(icon: "character.textbox", text: "\(model.metrics.effectiveWords) 字/词")
                metricBadge(icon: "waveform", text: "口播约 \(ScriptMetrics.formatDuration(model.metrics.estimatedSpeechSeconds()))")
                if model.panelState.totalScrollSeconds > 0.5 {
                    metricBadge(icon: "clock", text: "按当前速度 \(ScriptMetrics.formatDuration(model.panelState.totalScrollSeconds))")
                }
                if model.metrics.cueCount > 0 {
                    metricBadge(icon: "bookmark", text: "\(model.metrics.cueCount) 章节")
                }
                Spacer()
                if model.panelState.isVisible {
                    Text("进度 \(Int((model.panelState.progress * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private func quickInsertButton(_ title: String, symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .help(help)
    }

    private func colorSwatchButton(_ preset: ScriptColorPreset) -> some View {
        let swatchColor = Color(nsColor: ScriptColorCodec.nsColor(fromHex: preset.hex) ?? .systemRed)
        return Button {
            editorController.applyTextColor(hex: preset.hex)
        } label: {
            Circle()
                .fill(swatchColor)
                .frame(width: 17, height: 17)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.22), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help("\(preset.name)（\(preset.hint)）")
        .accessibilityLabel("标注为\(preset.name)")
    }

    private func metricBadge(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
            Text(text)
                .font(.caption.monospacedDigit())
        }
    }

    // MARK: - Right Inspector Pane

    private var inspectorPane: some View {
        VStack(spacing: 0) {
            Picker("设置分类", selection: $inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch inspectorTab {
                    case .display:
                        displaySettingsSection
                    case .playback:
                        playbackSettingsSection
                    case .device:
                        deviceSettingsSection
                    }
                }
                .padding(16)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(colorScheme == .dark ? 0.45 : 0.56))
    }

    // MARK: - Inspector Tab 1: Display & Typography

    private var displaySettingsSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 8) {
                Text("配色主题")
                    .font(.callout.weight(.medium))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(PrompterTheme.allCases) { theme in
                        themeSwatch(theme)
                    }
                }
            }

            Divider()

            sliderControl(
                "字号",
                value: $model.settings.fontSize,
                range: PrompterSettings.fontSizeRange,
                step: 1,
                formatted: "\(Int(model.settings.fontSize.rounded())) pt"
            )

            sliderControl(
                "行距",
                value: $model.settings.lineHeightMultiple,
                range: PrompterSettings.lineHeightRange,
                step: 0.05,
                formatted: String(format: "%.2fx", model.settings.lineHeightMultiple)
            )

            VStack(alignment: .leading, spacing: 4) {
                sliderControl(
                    "左右边距",
                    value: $model.settings.horizontalMargin,
                    range: PrompterSettings.marginRange,
                    step: 2,
                    formatted: "\(Int(model.settings.horizontalMargin.rounded())) pt"
                )
                Text("适当加大边距可收窄文字栏宽，减少眼球左右扫视")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("文字对齐")
                    .font(.callout)
                Spacer()
                Picker("文字对齐", selection: $model.settings.alignment) {
                    ForEach(PrompterAlignment.allCases) { align in
                        Text(align.displayName).tag(align)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
            }

            sliderControl(
                "窗口不透明度",
                value: $model.settings.opacity,
                range: PrompterSettings.opacityRange,
                step: 0.01,
                formatted: "\(Int((model.settings.opacity * 100).rounded()))%"
            )

            Divider()

            Toggle(isOn: $model.settings.showReadingGuide) {
                Label("显示阅读基准线", systemImage: "line.3.horizontal.decrease")
            }
            .toggleStyle(.switch)

            if model.settings.showReadingGuide {
                sliderControl(
                    "基准线位置（距顶部）",
                    value: $model.settings.guidePosition,
                    range: PrompterSettings.guidePositionRange,
                    step: 0.01,
                    formatted: "\(Int((model.settings.guidePosition * 100).rounded()))%"
                )
            }

            Toggle(isOn: $model.settings.edgeFade) {
                Label("上下边缘柔化渐隐", systemImage: "rectangle.topthird.inset.filled")
            }
            .toggleStyle(.switch)

            Toggle(isOn: $model.settings.parseMarkup) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("解析提词与颜色标记")
                    Text("# 章节 · 【提示】 · **重点** · 颜色/高亮")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
        }
    }

    private func themeSwatch(_ theme: PrompterTheme) -> some View {
        let selected = model.settings.theme == theme
        return Button {
            model.settings.theme = theme
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Aa")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(nsColor: theme.textColor))
                    Spacer()
                    Circle()
                        .fill(Color(nsColor: theme.guideAccentColor))
                        .frame(width: 7, height: 7)
                }
                Text(theme.displayName)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(nsColor: theme.textColor).opacity(0.88))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: theme.backgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(selected ? accent : Color.secondary.opacity(0.28), lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Inspector Tab 2: Playback & Voice Control

    private var playbackSettingsSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            sliderControl(
                "滚动速度",
                value: $model.settings.speed,
                range: PrompterSettings.speedRange,
                step: 1,
                formatted: "\(Int(model.settings.speed.rounded())) pt/s"
            )

            HStack(spacing: 6) {
                speedPresetButton("慢速", speed: 34)
                speedPresetButton("适中", speed: 54)
                speedPresetButton("较快", speed: 88)
                speedPresetButton("快速", speed: 125)
            }

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                Text("开始前倒计时")
                    .font(.callout)
                Picker("开始前倒计时", selection: $model.settings.countdownSeconds) {
                    Text("关闭").tag(0)
                    Text("3 秒").tag(3)
                    Text("5 秒").tag(5)
                    Text("10 秒").tag(10)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Toggle(isOn: $model.settings.pauseOnHover) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("鼠标悬停暂停")
                    Text("指针移入提词区时自动缓停")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: $model.settings.loopPlayback) {
                Text("播完自动循环")
            }
            .toggleStyle(.switch)

            Toggle(isOn: $model.settings.autoHideToolbar) {
                Text("播放时自动隐去顶部栏")
            }
            .toggleStyle(.switch)

            Divider()

            // Voice-Activated Scrolling Section
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.settings.voiceActivated) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("声控滚动（Beta）", systemImage: "mic.fill")
                            .font(.callout.weight(.medium))
                        Text("开口说话自动滚动，停顿思考自动缓停")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                if model.settings.voiceActivated {
                    VStack(alignment: .leading, spacing: 8) {
                        sliderControl(
                            "拾音灵敏度",
                            value: $model.settings.voiceSensitivity,
                            range: PrompterSettings.voiceSensitivityRange,
                            step: 0.02,
                            formatted: "\(Int((model.settings.voiceSensitivity * 100).rounded()))%"
                        )

                        // Live microphone meter with trigger threshold marker
                        voiceLevelMeter

                        HStack {
                            Button(model.isTestingVoice ? "停止试音" : "测试麦克风") {
                                model.isTestingVoice.toggle()
                            }
                            .controlSize(.small)

                            Spacer()

                            if model.voiceSpeaking {
                                Label("检测到人声", systemImage: "waveform")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.green)
                            } else if model.voiceStatus == .listening {
                                Text("等待说话…")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if case .permissionDenied = model.voiceStatus {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("未获得麦克风权限，请在系统设置中允许「超级提词器」访问麦克风。")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                                Button("打开麦克风隐私设置") {
                                    model.openMicrophonePrivacySettings()
                                }
                                .controlSize(.small)
                            }
                            .padding(8)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        } else if case .unavailable(let reason) = model.voiceStatus {
                            Text(reason)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(10)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func speedPresetButton(_ label: String, speed: Double) -> some View {
        let isActive = abs(model.settings.speed - speed) < 2
        return Button(label) {
            model.settings.speed = speed
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(isActive ? accent : .secondary)
        .frame(maxWidth: .infinity)
    }

    private var voiceLevelMeter: some View {
        let threshold = max(0.06, min(0.72, 0.68 - model.settings.voiceSensitivity * 0.63))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(0.2))
                RoundedRectangle(cornerRadius: 3)
                    .fill(model.voiceSpeaking ? Color.green : accent.opacity(0.65))
                    .frame(width: max(0, geo.size.width * min(max(model.voiceLevel, 0), 1)))
                Rectangle()
                    .fill(Color.orange)
                    .frame(width: 2)
                    .offset(x: geo.size.width * threshold)
            }
        }
        .frame(height: 8)
    }

    // MARK: - Inspector Tab 3: Device, Rig & Shortcuts

    private var deviceSettingsSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button {
                model.snapToCamera()
            } label: {
                Label("贴合顶部摄像头居中", systemImage: "camera.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("分光镜与画面翻转")
                    .font(.callout.weight(.medium))

                Toggle(isOn: $model.settings.mirrorHorizontal) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("水平镜像（⌥⌘M）")
                        Text("配合玻璃分光镜提词器使用")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: $model.settings.mirrorVertical) {
                    Text("垂直翻转")
                }
                .toggleStyle(.switch)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("窗口行为与录屏隐身")
                    .font(.callout.weight(.medium))

                Toggle(isOn: $model.settings.clickThrough) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("鼠标穿透模式（⌥⌘L）", systemImage: "cursorarrow.rays")
                        Text("开启后点击可穿透提词窗操作后方软件")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: $model.settings.excludeFromCapture) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("排除屏幕采集", systemImage: model.settings.excludeFromCapture ? "eye.slash" : "eye")
                        Text("在 OBS / 录屏软件画面中隐藏本应用")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                Text("全局快捷键")
                    .font(.callout.weight(.medium))
                shortcutRow("⌥⌘P", "显示 / 隐藏提词窗")
                shortcutRow("⌥⌘S", "播放 / 暂停")
                shortcutRow("⌥⌘R", "回到开头")
                shortcutRow("⌥⌘↑ / ↓", "实时加速 / 减速")
                shortcutRow("⌥⌘← / →", "上一段 / 下一段")
                shortcutRow("⌥⌘M", "切换水平镜像")
                shortcutRow("⌥⌘L", "切换鼠标穿透")
            }
            .padding(10)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func shortcutRow(_ keys: String, _ desc: String) -> some View {
        HStack {
            Text(desc)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
        }
    }

    // MARK: - Shared Slider Control

    private func sliderControl(
        _ label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        formatted: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                Spacer()
                Text(formatted)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            Slider(value: value, in: range, step: step) {
                Text(label)
            }
            .labelsHidden()
        }
    }

    // MARK: - Footer Status Bar

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "internaldrive")
                Text("自动保存在本机")
            }

            Text("·")
                .foregroundStyle(.tertiary)

            HStack(spacing: 4) {
                Image(systemName: model.settings.excludeFromCapture ? "eye.slash.fill" : "eye.fill")
                Text(model.settings.excludeFromCapture ? "录屏隐身已开启" : "录屏可见")
            }
            .foregroundStyle(model.settings.excludeFromCapture ? accent : Color.orange)

            if model.settings.clickThrough {
                HStack(spacing: 6) {
                    Image(systemName: "cursorarrow.rays")
                    Text("鼠标穿透中")
                    Button("退出") {
                        model.toggleClickThrough()
                    }
                    .buttonStyle(.link)
                    .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.15), in: Capsule())
                .foregroundStyle(.orange)
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 7, height: 7)
                Text(panelStatusText)
                    .monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var statusDotColor: Color {
        if model.panelState.countdownRemaining > 0 { return .orange }
        if model.panelState.isPlaying { return accent }
        if model.panelState.isVisible { return accent.opacity(0.6) }
        return Color.secondary.opacity(0.5)
    }

    private var panelStatusText: String {
        if model.panelState.countdownRemaining > 0 {
            return "倒计时 \(model.panelState.countdownRemaining) 秒…"
        }
        if model.panelState.isPlaying {
            let pct = Int((model.panelState.progress * 100).rounded())
            let rem = ScriptMetrics.formatDuration(model.panelState.remainingSeconds)
            if model.panelState.isHoverPaused {
                return "悬停暂停 · \(pct)%"
            }
            if model.settings.voiceActivated && !model.voiceSpeaking {
                return "声控待说话 · 剩余 \(rem)"
            }
            return "滚动中 · \(pct)% · 剩余 \(rem)"
        }
        if model.panelState.isVisible {
            return "提词窗已显示"
        }
        return "提词窗已隐藏"
    }

    // MARK: - Drag & Drop File Handler

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }

        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }
                guard let url = resolvedURL else { return }
                Task { @MainActor in
                    model.importFromURL(url)
                }
            }
        }
        return true
    }

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()
}
