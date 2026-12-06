import AppKit
import Carbon
import SuperPrompterCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = PrompterModel()
    private var window: NSWindow!
    private var statusBar: StatusBarController?
    private var hotKeys: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "超级提词器"
        window.minSize = NSSize(width: 840, height: 540)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EditorView(model: model))
        window.center()
        window.setFrameAutosaveName("EditorV2")

        model.editorWindow = window
        statusBar = StatusBarController(model: model) { [weak self] in
            self?.bringEditorToFront()
        }
        model.onStatusUpdate = { [weak self] in
            self?.statusBar?.updateButtonAppearance()
        }

        model.syncAll()
        installGlobalShortcuts()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        bringEditorToFront()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        bringEditorToFront()
        model.importFromURLs(urls)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flushPendingSave()
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private func bringEditorToFront() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Main Menu

    private func installMenu() {
        let menus = NSMenu()

        // App Menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于超级提词器", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏超级提词器", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出超级提词器", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menus.addItem(appItem)

        // File / Script Menu
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "稿件")
        addCommand(to: fileMenu, title: "新建稿件", action: #selector(newScript), key: "n")
        addCommand(to: fileMenu, title: "导入稿件…", action: #selector(importScript), key: "o")
        addCommand(to: fileMenu, title: "导出当前稿件…", action: #selector(exportScript), key: "e", modifiers: [.command, .shift])
        fileMenu.addItem(.separator())
        addCommand(to: fileMenu, title: "关闭编辑窗口", action: #selector(closeEditor), key: "w")
        fileItem.submenu = fileMenu
        menus.addItem(fileItem)

        // Edit Menu
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        menus.addItem(editItem)

        // Prompter Control Menu
        let promptItem = NSMenuItem()
        let prompt = NSMenu(title: "提词")
        addCommand(to: prompt, title: "显示或隐藏提词窗", action: #selector(togglePanel), key: "p", modifiers: [.command, .option])
        addCommand(to: prompt, title: "播放或暂停", action: #selector(togglePlayback), key: "s", modifiers: [.command, .option])
        addCommand(to: prompt, title: "回到开头", action: #selector(reset), key: "r", modifiers: [.command, .option])
        prompt.addItem(.separator())
        addCommand(to: prompt, title: "上一段 / 回退", action: #selector(prevCue), key: String(UnicodeScalar(NSLeftArrowFunctionKey)!), modifiers: [.command, .option])
        addCommand(to: prompt, title: "下一段 / 前进", action: #selector(nextCue), key: String(UnicodeScalar(NSRightArrowFunctionKey)!), modifiers: [.command, .option])
        addCommand(to: prompt, title: "加快滚动速度", action: #selector(speedUp), key: String(UnicodeScalar(NSUpArrowFunctionKey)!), modifiers: [.command, .option])
        addCommand(to: prompt, title: "减慢滚动速度", action: #selector(speedDown), key: String(UnicodeScalar(NSDownArrowFunctionKey)!), modifiers: [.command, .option])
        prompt.addItem(.separator())
        addCommand(to: prompt, title: "贴合顶部摄像头居中", action: #selector(snapCamera), key: "0", modifiers: [.command, .option])
        addCommand(to: prompt, title: "切换水平镜像", action: #selector(toggleMirror), key: "m", modifiers: [.command, .option])
        addCommand(to: prompt, title: "切换鼠标穿透模式", action: #selector(toggleClickThrough), key: "l", modifiers: [.command, .option])
        promptItem.submenu = prompt
        menus.addItem(promptItem)

        NSApp.mainMenu = menus
    }

    private func addCommand(
        to menu: NSMenu,
        title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = .command
    ) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        item.keyEquivalentModifierMask = modifiers
    }

    // MARK: - Global Carbon Hotkeys

    private func installGlobalShortcuts() {
        var event = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let delegate = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let result = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKey
            )
            guard result == noErr else { return result }
            let app = Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                switch hotKey.id {
                case 1: app.togglePanel()
                case 2: app.togglePlayback()
                case 3: app.reset()
                case 4: app.speedUp()
                case 5: app.speedDown()
                case 6: app.prevCue()
                case 7: app.nextCue()
                case 8: app.toggleMirror()
                case 9: app.toggleClickThrough()
                default: break
                }
            }
            return noErr
        }, 1, &event, delegate, &eventHandler)
        guard status == noErr else { return }

        let bindings: [(Int, Int)] = [
            (kVK_ANSI_P, 1),
            (kVK_ANSI_S, 2),
            (kVK_ANSI_R, 3),
            (kVK_UpArrow, 4),
            (kVK_DownArrow, 5),
            (kVK_LeftArrow, 6),
            (kVK_RightArrow, 7),
            (kVK_ANSI_M, 8),
            (kVK_ANSI_L, 9)
        ]

        for (key, id) in bindings {
            var ref: EventHotKeyRef?
            let identifier = EventHotKeyID(signature: 0x5350524D, id: UInt32(id))
            if RegisterEventHotKey(
                UInt32(key),
                UInt32(cmdKey | optionKey),
                identifier,
                GetApplicationEventTarget(),
                0,
                &ref
            ) == noErr, let ref {
                hotKeys.append(ref)
            }
        }
    }

    // MARK: - Actions

    @objc private func newScript() { model.createScript() }
    @objc private func importScript() { model.openScriptDialog() }
    @objc private func exportScript() { model.exportCurrentScriptDialog() }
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
    @objc private func closeEditor() { window.performClose(nil) }
}

@main
struct SuperPrompterApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
