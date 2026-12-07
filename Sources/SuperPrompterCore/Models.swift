import AppKit
import Foundation

public struct ScriptItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var content: String
    public var createdAt: Date
    public var updatedAt: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        title: String = "未命名稿件",
        content: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isPinned = isPinned
    }

    public var hasSpeakableContent: Bool {
        content.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let firstLine = ScriptColorCodec.stripColorTags(from: content)
            .split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty })
        {
            let cleaned = firstLine.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            if !cleaned.isEmpty {
                return String(cleaned.prefix(24))
            }
        }
        return "未命名稿件"
    }

    public var previewLine: String {
        for rawLine in ScriptColorCodec.stripColorTags(from: content).split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return String(trimmed.prefix(60))
            }
        }
        return "空白稿件"
    }
}

public enum PrompterTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case studioDark
    case broadcastYellow
    case softGreen
    case paperLight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .studioDark: return "经典暗黑"
        case .broadcastYellow: return "广电高对比"
        case .softGreen: return "护眼墨绿"
        case .paperLight: return "日间白纸"
        }
    }

    public var isDark: Bool {
        self != .paperLight
    }

    public var backgroundColor: NSColor {
        switch self {
        case .studioDark:
            return NSColor(srgbRed: 0.055, green: 0.068, blue: 0.088, alpha: 1)
        case .broadcastYellow:
            return NSColor(srgbRed: 0.03, green: 0.03, blue: 0.035, alpha: 1)
        case .softGreen:
            return NSColor(srgbRed: 0.045, green: 0.082, blue: 0.064, alpha: 1)
        case .paperLight:
            return NSColor(srgbRed: 0.975, green: 0.970, blue: 0.955, alpha: 1)
        }
    }

    public var textColor: NSColor {
        switch self {
        case .studioDark:
            return NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1)
        case .broadcastYellow:
            return NSColor(srgbRed: 1.0, green: 0.89, blue: 0.36, alpha: 1)
        case .softGreen:
            return NSColor(srgbRed: 0.82, green: 0.96, blue: 0.86, alpha: 1)
        case .paperLight:
            return NSColor(srgbRed: 0.09, green: 0.10, blue: 0.13, alpha: 1)
        }
    }

    public var headingColor: NSColor {
        switch self {
        case .studioDark:
            return NSColor(srgbRed: 0.35, green: 0.87, blue: 0.80, alpha: 1)
        case .broadcastYellow:
            return NSColor(srgbRed: 0.42, green: 0.92, blue: 1.0, alpha: 1)
        case .softGreen:
            return NSColor(srgbRed: 0.48, green: 0.96, blue: 0.67, alpha: 1)
        case .paperLight:
            return NSColor(srgbRed: 0.03, green: 0.47, blue: 0.43, alpha: 1)
        }
    }

    public var emphasisColor: NSColor {
        switch self {
        case .studioDark:
            return NSColor(srgbRed: 1.0, green: 0.84, blue: 0.38, alpha: 1)
        case .broadcastYellow:
            return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
        case .softGreen:
            return NSColor(srgbRed: 1.0, green: 0.91, blue: 0.50, alpha: 1)
        case .paperLight:
            return NSColor(srgbRed: 0.78, green: 0.24, blue: 0.08, alpha: 1)
        }
    }

    public var cueColor: NSColor {
        switch self {
        case .studioDark:
            return NSColor(srgbRed: 1.0, green: 0.65, blue: 0.36, alpha: 0.95)
        case .broadcastYellow:
            return NSColor(srgbRed: 0.64, green: 0.95, blue: 0.62, alpha: 0.95)
        case .softGreen:
            return NSColor(srgbRed: 0.99, green: 0.75, blue: 0.42, alpha: 0.95)
        case .paperLight:
            return NSColor(srgbRed: 0.52, green: 0.36, blue: 0.10, alpha: 0.95)
        }
    }

    public var guideAccentColor: NSColor {
        switch self {
        case .studioDark:
            return NSColor(srgbRed: 0.16, green: 0.78, blue: 0.70, alpha: 1)
        case .broadcastYellow:
            return NSColor(srgbRed: 1.0, green: 0.78, blue: 0.22, alpha: 1)
        case .softGreen:
            return NSColor(srgbRed: 0.36, green: 0.88, blue: 0.56, alpha: 1)
        case .paperLight:
            return NSColor(srgbRed: 0.04, green: 0.54, blue: 0.49, alpha: 1)
        }
    }

    public var guideBandColor: NSColor {
        guideAccentColor.withAlphaComponent(isDark ? 0.14 : 0.12)
    }

    public var dividerColor: NSColor {
        textColor.withAlphaComponent(0.28)
    }
}

public enum PrompterAlignment: String, CaseIterable, Codable, Identifiable, Sendable {
    case left
    case center

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .left: return "左对齐"
        case .center: return "居中"
        }
    }

    public var nsAlignment: NSTextAlignment {
        switch self {
        case .left: return .left
        case .center: return .center
        }
    }
}

public struct PrompterSettings: Codable, Equatable, Sendable {
    public static let fontSizeRange: ClosedRange<Double> = 20...120
    public static let lineHeightRange: ClosedRange<Double> = 1.1...2.2
    public static let marginRange: ClosedRange<Double> = 16...180
    public static let speedRange: ClosedRange<Double> = 10...260
    public static let opacityRange: ClosedRange<Double> = 0.35...1.0
    public static let guidePositionRange: ClosedRange<Double> = 0.15...0.55
    public static let voiceSensitivityRange: ClosedRange<Double> = 0.05...0.95
    public static let countdownChoices: [Int] = [0, 3, 5, 10]

    // Display & typography
    public var fontSize: Double = 40
    public var lineHeightMultiple: Double = 1.42
    public var horizontalMargin: Double = 36
    public var alignment: PrompterAlignment = .left
    public var theme: PrompterTheme = .studioDark
    public var opacity: Double = 0.92
    public var parseMarkup: Bool = true

    // Focus & reading guide
    public var showReadingGuide: Bool = true
    public var guidePosition: Double = 0.30
    public var edgeFade: Bool = true

    // Playback & rhythm
    public var speed: Double = 54
    public var countdownSeconds: Int = 3
    public var pauseOnHover: Bool = false
    public var loopPlayback: Bool = false
    public var autoHideToolbar: Bool = true

    // Hardware & window
    public var mirrorHorizontal: Bool = false
    public var mirrorVertical: Bool = false
    public var excludeFromCapture: Bool = true
    public var clickThrough: Bool = false

    // Voice-activated scrolling
    public var voiceActivated: Bool = false
    public var voiceSensitivity: Double = 0.55

    public init() {}

    public mutating func clamp() {
        fontSize = fontSize.clamped(to: Self.fontSizeRange)
        lineHeightMultiple = lineHeightMultiple.clamped(to: Self.lineHeightRange)
        horizontalMargin = horizontalMargin.clamped(to: Self.marginRange)
        speed = speed.clamped(to: Self.speedRange)
        opacity = opacity.clamped(to: Self.opacityRange)
        guidePosition = guidePosition.clamped(to: Self.guidePositionRange)
        voiceSensitivity = voiceSensitivity.clamped(to: Self.voiceSensitivityRange)
        if !Self.countdownChoices.contains(countdownSeconds) {
            countdownSeconds = 3
        }
    }

    public static func load(from defaults: UserDefaults = .standard) -> PrompterSettings {
        if let data = defaults.data(forKey: "prompterSettingsV2"),
           var decoded = try? JSONDecoder().decode(PrompterSettings.self, from: data)
        {
            decoded.clamp()
            // Never launch stuck in click-through from a previous session
            decoded.clickThrough = false
            return decoded
        }

        // Seamless migration from v1 UserDefaults keys
        var migrated = PrompterSettings()
        if let v1Font = defaults.object(forKey: "fontSize") as? Double {
            migrated.fontSize = v1Font
        }
        if let v1Speed = defaults.object(forKey: "speed") as? Double {
            migrated.speed = v1Speed
        }
        if let v1Opacity = defaults.object(forKey: "opacity") as? Double {
            migrated.opacity = v1Opacity
        }
        if let v1Exclude = defaults.object(forKey: "exclude") as? Bool {
            migrated.excludeFromCapture = v1Exclude
        }
        migrated.clamp()
        return migrated
    }

    public func save(to defaults: UserDefaults = .standard) {
        var copy = self
        copy.clamp()
        if let data = try? JSONEncoder().encode(copy) {
            defaults.set(data, forKey: "prompterSettingsV2")
        }
        // Keep v1 keys mirrored for backwards safety
        defaults.set(copy.fontSize, forKey: "fontSize")
        defaults.set(copy.speed, forKey: "speed")
        defaults.set(copy.opacity, forKey: "opacity")
        defaults.set(copy.excludeFromCapture, forKey: "exclude")
    }
}

public extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
