import Foundation

public struct ScriptLibrarySnapshot: Codable, Equatable, Sendable {
    public var scripts: [ScriptItem]
    public var selectedScriptID: UUID?

    public init(scripts: [ScriptItem], selectedScriptID: UUID?) {
        self.scripts = scripts
        self.selectedScriptID = selectedScriptID
    }
}

public final class ScriptStore {
    public let storageURL: URL
    private let defaults: UserDefaults

    public static var defaultStorageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("SuperPrompter", isDirectory: true)
            .appendingPathComponent("scripts.json")
    }

    public init(storageURL: URL = ScriptStore.defaultStorageURL, defaults: UserDefaults = .standard) {
        self.storageURL = storageURL
        self.defaults = defaults
    }

    public func load() -> ScriptLibrarySnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: storageURL),
           let snapshot = try? decoder.decode(ScriptLibrarySnapshot.self, from: data),
           !snapshot.scripts.isEmpty
        {
            let selected = snapshot.scripts.contains(where: { $0.id == snapshot.selectedScriptID })
                ? snapshot.selectedScriptID
                : snapshot.scripts.first?.id
            return ScriptLibrarySnapshot(scripts: snapshot.scripts, selectedScriptID: selected)
        }

        // First launch on v2: migrate any existing v1 UserDefaults script seamlessly
        if let legacyText = defaults.string(forKey: "script"),
           legacyText.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
        {
            let migrated = ScriptItem(title: "我的稿件", content: legacyText)
            let snapshot = ScriptLibrarySnapshot(scripts: [migrated], selectedScriptID: migrated.id)
            save(snapshot)
            return snapshot
        }

        let welcome = Self.makeWelcomeScript()
        let snapshot = ScriptLibrarySnapshot(scripts: [welcome], selectedScriptID: welcome.id)
        save(snapshot)
        return snapshot
    }

    public func save(_ snapshot: ScriptLibrarySnapshot) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        do {
            let directory = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try encoder.encode(snapshot)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Keep UserDefaults fallback updated for the selected script
        }

        if let selected = snapshot.scripts.first(where: { $0.id == snapshot.selectedScriptID }) ?? snapshot.scripts.first {
            defaults.set(selected.content, forKey: "script")
        }
    }

    public static func makeWelcomeScript() -> ScriptItem {
        let sample = """
        # 开场白
        【微笑看镜头，停顿一秒】
        大家好，欢迎使用 **超级提词器**。

        现在你可以把提词窗贴合在屏幕顶部摄像头下方，让眼神自然保持直视镜头，**避免来回扫视**。

        # 实用提示
        【放慢语速】
        1. 用 # 标题 划分章节，按 **⌥⌘← / ⌥⌘→** 可快速跳段重录。
        2. 用【动作或停顿提示】区分非口播内容，选中文字点击上方圆点即可标为 <span style="color:#FF5A5F">红字提醒</span>、<span style="color:#20C997">绿字微笑</span> 或 <mark>荧光高亮</mark>。
        3. 播放时按 **⌥⌘↑ / ⌥⌘↓** 可实时微调滚动速度，按 **⌥⌘L** 可开启鼠标穿透。

        # 专业模式
        如果你搭配了物理分光镜提词器，可以按 **⌥⌘M** 一键开启水平镜像；也可以在右侧「播放」设置中打开 **声控滚动**，实现说话时自动滚、停顿时自动缓停。

        【自然收尾，保持微笑】
        现在就点击左上角「新建稿件」或直接清空这段示例，开始录制你的内容吧！
        """
        return ScriptItem(title: "使用示例稿", content: sample)
    }
}
