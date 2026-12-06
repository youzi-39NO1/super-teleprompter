import AppKit
import QuartzCore
import SuperPrompterCore

struct PromptPanelSnapshot: Equatable {
    var isVisible: Bool = false
    var isPlaying: Bool = false
    var countdownRemaining: Int = 0
    var progress: Double = 0
    var remainingSeconds: TimeInterval = 0
    var totalScrollSeconds: TimeInterval = 0
    var activeCueIndex: Int? = nil
    var cues: [ScriptCue] = []
    var isHoverPaused: Bool = false
}

// MARK: - Custom Non-Activating Floating Panel

@MainActor
private final class ReadingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Mirrorable Stage View (Sublayer Transform Without Affecting Layout)

@MainActor
private final class MirrorContainerView: NSView {
    var mirrorHorizontal = false { didSet { updateTransform() } }
    var mirrorVertical = false { didSet { updateTransform() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        updateTransform()
    }

    private func updateTransform() {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !mirrorHorizontal && !mirrorVertical {
            layer.sublayerTransform = CATransform3DIdentity
        } else {
            let cx = bounds.midX
            let cy = bounds.midY
            var transform = CATransform3DIdentity
            transform = CATransform3DTranslate(transform, cx, cy, 0)
            transform = CATransform3DScale(
                transform,
                mirrorHorizontal ? -1.0 : 1.0,
                mirrorVertical ? -1.0 : 1.0,
                1.0
            )
            transform = CATransform3DTranslate(transform, -cx, -cy, 0)
            layer.sublayerTransform = transform
        }
        CATransaction.commit()
    }
}

// MARK: - Edge-Fade Stage Container

@MainActor
private final class EdgeFadeStageView: NSView {
    var edgeFadeEnabled = true { didSet { updateMask() } }
    private let fadeMask = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        fadeMask.startPoint = CGPoint(x: 0.5, y: 0.0)
        fadeMask.endPoint = CGPoint(x: 0.5, y: 1.0)
        fadeMask.colors = [
            NSColor.clear.cgColor,
            NSColor.black.cgColor,
            NSColor.black.cgColor,
            NSColor.clear.cgColor
        ]
        fadeMask.locations = [0.0, 0.16, 0.84, 1.0]
        updateMask()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = bounds
        CATransaction.commit()
    }

    private func updateMask() {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = bounds
        layer.mask = edgeFadeEnabled ? fadeMask : nil
        CATransaction.commit()
    }
}

// MARK: - Reading Focus Eye-Line Guide Overlay

@MainActor
private final class ReadingGuideView: NSView {
    var guideRatio: CGFloat = 0.30 { didSet { needsDisplay = true } }
    var bandHeight: CGFloat = 56 { didSet { needsDisplay = true } }
    var bandColor: NSColor = NSColor.systemTeal.withAlphaComponent(0.14) { didSet { needsDisplay = true } }
    var accentColor: NSColor = NSColor.systemTeal { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard bounds.height > 40 else { return }

        let centerY = bounds.height * guideRatio
        let clampedHeight = min(max(36, bandHeight), bounds.height * 0.52)
        let bandRect = NSRect(
            x: 0,
            y: centerY - clampedHeight / 2,
            width: bounds.width,
            height: clampedHeight
        )

        // Subtle focus highlight band
        bandColor.setFill()
        bandRect.fill()

        // Hairline top & bottom borders
        let lineColor = accentColor.withAlphaComponent(0.26)
        lineColor.setFill()
        NSRect(x: 0, y: bandRect.minY, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: bandRect.maxY - 1, width: bounds.width, height: 1).fill()

        // Left & right eye-line pointer chevrons
        let pointerWidth: CGFloat = 9
        let pointerHalfHeight: CGFloat = 6.5

        accentColor.withAlphaComponent(0.92).setFill()

        let leftPointer = NSBezierPath()
        leftPointer.move(to: NSPoint(x: 3, y: centerY - pointerHalfHeight))
        leftPointer.line(to: NSPoint(x: 3 + pointerWidth, y: centerY))
        leftPointer.line(to: NSPoint(x: 3, y: centerY + pointerHalfHeight))
        leftPointer.close()
        leftPointer.fill()

        let rightPointer = NSBezierPath()
        rightPointer.move(to: NSPoint(x: bounds.width - 3, y: centerY - pointerHalfHeight))
        rightPointer.line(to: NSPoint(x: bounds.width - 3 - pointerWidth, y: centerY))
        rightPointer.line(to: NSPoint(x: bounds.width - 3, y: centerY + pointerHalfHeight))
        rightPointer.close()
        rightPointer.fill()
    }
}

// MARK: - Countdown Overlay View

@MainActor
private final class CountdownOverlayView: NSView {
    private let badge = NSView()
    private let numberLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "准备看镜头")

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true

        badge.wantsLayer = true
        badge.layer?.cornerRadius = 22
        badge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.76).cgColor
        badge.layer?.borderWidth = 1.5
        badge.layer?.borderColor = NSColor.systemTeal.withAlphaComponent(0.75).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false

        numberLabel.font = .monospacedDigitSystemFont(ofSize: 64, weight: .bold)
        numberLabel.textColor = .white
        numberLabel.alignment = .center
        numberLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        subtitleLabel.textColor = NSColor.white.withAlphaComponent(0.82)
        subtitleLabel.alignment = .center
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        badge.addSubview(numberLabel)
        badge.addSubview(subtitleLabel)
        addSubview(badge)

        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 148),
            badge.heightAnchor.constraint(equalToConstant: 118),
            numberLabel.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            numberLabel.topAnchor.constraint(equalTo: badge.topAnchor, constant: 12),
            subtitleLabel.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            subtitleLabel.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(seconds: Int, accent: NSColor) {
        if seconds > 0 {
            numberLabel.stringValue = "\(seconds)"
            badge.layer?.borderColor = accent.withAlphaComponent(0.85).cgColor
            isHidden = false
        } else {
            isHidden = true
        }
    }
}

// MARK: - Interactive Scrubbing Progress Bar With Chapter Ticks

@MainActor
private final class PrompterProgressBar: NSView {
    var progress: Double = 0 { didSet { needsDisplay = true } }
    var cueRatios: [Double] = [] { didSet { needsDisplay = true } }
    var accentColor: NSColor = .systemTeal { didSet { needsDisplay = true } }
    var trackColor: NSColor = NSColor.white.withAlphaComponent(0.16) { didSet { needsDisplay = true } }
    var onScrub: ((Double) -> Void)?

    private var isHovered = false
    private var tracking: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        scrub(from: event)
    }

    override func mouseDragged(with event: NSEvent) {
        scrub(from: event)
    }

    private func scrub(from event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard bounds.width > 0 else { return }
        let ratio = min(max(Double(local.x / bounds.width), 0), 1)
        progress = ratio
        onScrub?(ratio)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let barHeight: CGFloat = isHovered ? 6 : 3.5
        let insetX: CGFloat = 12
        let trackWidth = max(1, bounds.width - insetX * 2)
        let y = (bounds.height - barHeight) / 2
        let trackRect = NSRect(x: insetX, y: y, width: trackWidth, height: barHeight)

        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        trackColor.setFill()
        trackPath.fill()

        let fillWidth = trackWidth * CGFloat(min(max(progress, 0), 1))
        if fillWidth > 0.5 {
            let fillRect = NSRect(x: insetX, y: y, width: fillWidth, height: barHeight)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
            accentColor.setFill()
            fillPath.fill()
        }

        // Chapter cue markers along the track
        let tickColor = NSColor.white.withAlphaComponent(isHovered ? 0.85 : 0.55)
        tickColor.setFill()
        for ratio in cueRatios {
            let clamped = min(max(ratio, 0), 1)
            let tickX = insetX + trackWidth * CGFloat(clamped)
            NSRect(x: tickX - 1, y: y - 1.5, width: 2, height: barHeight + 3).fill()
        }

        if isHovered {
            let thumbDiameter: CGFloat = 10
            let thumbX = insetX + fillWidth - thumbDiameter / 2
            let thumbRect = NSRect(
                x: thumbX,
                y: (bounds.height - thumbDiameter) / 2,
                width: thumbDiameter,
                height: thumbDiameter
            )
            NSColor.white.setFill()
            NSBezierPath(ovalIn: thumbRect).fill()
        }
    }
}

// MARK: - Tracking Root Content View (Hover Detection For Auto-Hide HUD & Pause-On-Hover)

@MainActor
private final class TrackingPanelContentView: NSView {
    var onHoverChange: ((Bool, NSPoint) -> Void)?
    private var tracking: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        onHoverChange?(true, local)
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        onHoverChange?(true, local)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false, .zero)
    }
}

// MARK: - PromptPanel Controller

@MainActor
final class PromptPanel: NSObject, NSWindowDelegate {
    struct Callbacks {
        var onStateChange: () -> Void
        var onAdjustSpeed: (Double) -> Void
        var onAdjustFontSize: (Double) -> Void
        var onToggleMirrorHorizontal: () -> Void
        var onToggleClickThrough: () -> Void
    }

    private let window: ReadingPanel
    private let rootView = TrackingPanelContentView()
    private let stageView = EdgeFadeStageView()
    private let mirrorContainer = MirrorContainerView()
    private let scroll = NSScrollView()
    private let reader = NSTextView()
    private let guideView = ReadingGuideView()
    private let countdownView = CountdownOverlayView()
    private let progressBar = PrompterProgressBar()

    // Floating HUD Controls
    private let hudBackdrop = NSView()
    private let snapButton = NSButton()
    private let mirrorButton = NSButton()
    private let clickThroughButton = NSButton()
    private let voiceBadge = NSView()
    private let voiceDot = NSView()
    private let voiceLabel = NSTextField(labelWithString: "声控")
    private let prevCueButton = NSButton()
    private let playButton = NSButton()
    private let resetButton = NSButton()
    private let nextCueButton = NSButton()
    private let speedDownButton = NSButton()
    private let speedValueLabel = NSTextField(labelWithString: "54")
    private let speedUpButton = NSButton()
    private let fontDownButton = NSButton()
    private let fontUpButton = NSButton()
    private let timeLabel = NSTextField(labelWithString: "00:00")
    private let clickThroughPill = NSTextField(labelWithString: "鼠标穿透中 · ⌥⌘L 退出")

    private let callbacks: Callbacks

    // Scroll & timing state
    private var displayLink: AnyObject? // CADisplayLink on macOS 14+
    private var fallbackTimer: Timer?
    private var countdownTimer: Timer?
    private var countdownRemaining = 0
    private var lastTick: TimeInterval = 0
    private var velocityFactor: Double = 0
    private var position: CGFloat = 0
    private var minScrollY: CGFloat = 0
    private var maxScrollY: CGFloat = 0

    // Script & settings state
    private var rawText = ""
    private var settings = PrompterSettings()
    private var cues: [ScriptCue] = []
    private var cueYPositions: [CGFloat] = []
    private var isVoiceSpeaking = false
    private var isPointerInside = false
    private var isPointerInReadingZone = false
    private var lastReportedTime = -1
    private var lastReportedProgressBucket = -1
    private var isInitialized = false
    private var isAdjustingScroll = false

    private var isScrollLoopRunning: Bool {
        displayLink != nil || fallbackTimer != nil
    }

    var isVisible: Bool { window.isVisible }
    var isPlaying: Bool { isScrollLoopRunning }
    var isCountingDown: Bool { countdownRemaining > 0 }

    var snapshot: PromptPanelSnapshot {
        let totalRange = max(0, maxScrollY - minScrollY)
        let ratio = totalRange > 0.5 ? min(max(Double((position - minScrollY) / totalRange), 0), 1) : 0
        let remainingDist = max(0, maxScrollY - position)
        let remainingSec = settings.speed > 0 ? Double(remainingDist) / settings.speed : 0
        let totalSec = settings.speed > 0 ? Double(totalRange) / settings.speed : 0
        return PromptPanelSnapshot(
            isVisible: isVisible,
            isPlaying: isPlaying,
            countdownRemaining: countdownRemaining,
            progress: ratio,
            remainingSeconds: remainingSec,
            totalScrollSeconds: totalSec,
            activeCueIndex: currentCueIndex(),
            cues: cues,
            isHoverPaused: settings.pauseOnHover && isPlaying && isPointerInReadingZone
        )
    }

    init(callbacks: Callbacks) {
        self.callbacks = callbacks
        window = ReadingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 290),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        configureWindow()
        configureHierarchy()
        positionDefaultFrame()
        window.layoutIfNeeded()
        window.delegate = self
        observeScrollBounds()
        isInitialized = true
    }

    // MARK: - Window & View Setup

    private func configureWindow() {
        window.title = "悬浮提词"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isFloatingPanel = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.contentMinSize = NSSize(width: 480, height: 180)
        window.sharingType = .none
        window.contentView = rootView
    }

    private func configureHierarchy() {
        rootView.wantsLayer = true
        rootView.onHoverChange = { [weak self] inside, point in
            self?.handleHover(inside: inside, point: point)
        }

        // ScrollView & TextView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.verticalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false

        reader.isEditable = false
        reader.isSelectable = false
        reader.isRichText = true
        reader.drawsBackground = false
        reader.isVerticallyResizable = true
        reader.isHorizontallyResizable = false
        reader.minSize = .zero
        reader.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        reader.autoresizingMask = [.width]
        reader.textContainer?.widthTracksTextView = true
        reader.textContainer?.containerSize = NSSize(width: 680, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = reader

        mirrorContainer.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        mirrorContainer.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: mirrorContainer.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: mirrorContainer.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: mirrorContainer.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: mirrorContainer.bottomAnchor)
        ])

        stageView.translatesAutoresizingMaskIntoConstraints = false
        guideView.translatesAutoresizingMaskIntoConstraints = false
        stageView.addSubview(mirrorContainer)
        stageView.addSubview(guideView)
        NSLayoutConstraint.activate([
            mirrorContainer.topAnchor.constraint(equalTo: stageView.topAnchor),
            mirrorContainer.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
            mirrorContainer.trailingAnchor.constraint(equalTo: stageView.trailingAnchor),
            mirrorContainer.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),
            guideView.topAnchor.constraint(equalTo: stageView.topAnchor),
            guideView.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
            guideView.trailingAnchor.constraint(equalTo: stageView.trailingAnchor),
            guideView.bottomAnchor.constraint(equalTo: stageView.bottomAnchor)
        ])

        // Floating Top HUD
        configureHUD()

        // Progress Bar
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.onScrub = { [weak self] ratio in
            self?.seek(toProgress: ratio)
        }

        // Countdown Overlay
        countdownView.translatesAutoresizingMaskIntoConstraints = false

        // Click-through status pill
        clickThroughPill.font = .systemFont(ofSize: 11, weight: .semibold)
        clickThroughPill.textColor = .white
        clickThroughPill.drawsBackground = true
        clickThroughPill.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.82)
        clickThroughPill.alignment = .center
        clickThroughPill.wantsLayer = true
        clickThroughPill.layer?.cornerRadius = 8
        clickThroughPill.layer?.masksToBounds = true
        clickThroughPill.isHidden = true
        clickThroughPill.translatesAutoresizingMaskIntoConstraints = false

        rootView.addSubview(stageView)
        rootView.addSubview(hudBackdrop)
        rootView.addSubview(countdownView)
        rootView.addSubview(progressBar)
        rootView.addSubview(clickThroughPill)

        NSLayoutConstraint.activate([
            hudBackdrop.topAnchor.constraint(equalTo: rootView.topAnchor),
            hudBackdrop.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            hudBackdrop.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            hudBackdrop.heightAnchor.constraint(equalToConstant: 36),

            stageView.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 6),
            stageView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            stageView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            stageView.bottomAnchor.constraint(equalTo: progressBar.topAnchor),

            progressBar.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            progressBar.bottomAnchor.constraint(equalTo: rootView.bottomAnchor, constant: -3),
            progressBar.heightAnchor.constraint(equalToConstant: 16),

            countdownView.topAnchor.constraint(equalTo: stageView.topAnchor),
            countdownView.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
            countdownView.trailingAnchor.constraint(equalTo: stageView.trailingAnchor),
            countdownView.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),

            clickThroughPill.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -12),
            clickThroughPill.bottomAnchor.constraint(equalTo: progressBar.topAnchor, constant: -6),
            clickThroughPill.widthAnchor.constraint(equalToConstant: 146),
            clickThroughPill.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    private func configureHUD() {
        hudBackdrop.wantsLayer = true
        hudBackdrop.translatesAutoresizingMaskIntoConstraints = false

        configureIconButton(snapButton, symbol: "camera.viewfinder", tooltip: "贴合顶部摄像头居中", action: #selector(handleSnapCamera))
        configureIconButton(mirrorButton, symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", tooltip: "水平镜像 (⌥⌘M)", action: #selector(handleToggleMirror))
        configureIconButton(clickThroughButton, symbol: "cursorarrow.rays", tooltip: "鼠标穿透模式 (⌥⌘L)", action: #selector(handleToggleClickThrough))

        // Voice status badge
        voiceBadge.wantsLayer = true
        voiceBadge.layer?.cornerRadius = 9
        voiceBadge.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
        voiceBadge.isHidden = true
        voiceBadge.translatesAutoresizingMaskIntoConstraints = false

        voiceDot.wantsLayer = true
        voiceDot.layer?.cornerRadius = 3.5
        voiceDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
        voiceDot.translatesAutoresizingMaskIntoConstraints = false

        voiceLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        voiceLabel.textColor = .secondaryLabelColor
        voiceLabel.translatesAutoresizingMaskIntoConstraints = false

        voiceBadge.addSubview(voiceDot)
        voiceBadge.addSubview(voiceLabel)
        NSLayoutConstraint.activate([
            voiceBadge.heightAnchor.constraint(equalToConstant: 19),
            voiceDot.leadingAnchor.constraint(equalTo: voiceBadge.leadingAnchor, constant: 6),
            voiceDot.centerYAnchor.constraint(equalTo: voiceBadge.centerYAnchor),
            voiceDot.widthAnchor.constraint(equalToConstant: 7),
            voiceDot.heightAnchor.constraint(equalToConstant: 7),
            voiceLabel.leadingAnchor.constraint(equalTo: voiceDot.trailingAnchor, constant: 4),
            voiceLabel.trailingAnchor.constraint(equalTo: voiceBadge.trailingAnchor, constant: -7),
            voiceLabel.centerYAnchor.constraint(equalTo: voiceBadge.centerYAnchor)
        ])

        // Transport buttons
        configureIconButton(prevCueButton, symbol: "backward.frame.fill", tooltip: "上一段 / 回退 (⌥⌘←)", action: #selector(jumpPreviousCue))
        configureIconButton(playButton, symbol: "play.fill", tooltip: "播放或暂停 (⌥⌘S)", action: #selector(togglePlayback))
        configureIconButton(resetButton, symbol: "backward.end.fill", tooltip: "回到开头 (⌥⌘R)", action: #selector(reset))
        configureIconButton(nextCueButton, symbol: "forward.frame.fill", tooltip: "下一段 / 前进 (⌥⌘→)", action: #selector(jumpNextCue))

        // Live Speed & Font Steppers
        configureIconButton(speedDownButton, symbol: "minus", tooltip: "减速 (⌥⌘↓)", action: #selector(decreaseSpeed), width: 20)
        configureIconButton(speedUpButton, symbol: "plus", tooltip: "加速 (⌥⌘↑)", action: #selector(increaseSpeed), width: 20)
        speedValueLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        speedValueLabel.alignment = .center
        speedValueLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true

        configureTextButton(fontDownButton, title: "A-", tooltip: "减小字号", action: #selector(decreaseFont))
        configureTextButton(fontUpButton, title: "A+", tooltip: "增大字号", action: #selector(increaseFont))

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        timeLabel.alignment = .right
        timeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true

        let leftStack = NSStackView(views: [snapButton, mirrorButton, clickThroughButton, voiceBadge])
        leftStack.spacing = 4
        leftStack.alignment = .centerY
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        let centerStack = NSStackView(views: [prevCueButton, playButton, resetButton, nextCueButton])
        centerStack.spacing = 4
        centerStack.alignment = .centerY
        centerStack.translatesAutoresizingMaskIntoConstraints = false

        let speedPill = NSStackView(views: [speedDownButton, speedValueLabel, speedUpButton])
        speedPill.spacing = 1
        speedPill.alignment = .centerY

        let fontPill = NSStackView(views: [fontDownButton, fontUpButton])
        fontPill.spacing = 1
        fontPill.alignment = .centerY

        let rightStack = NSStackView(views: [speedPill, fontPill, timeLabel])
        rightStack.spacing = 6
        rightStack.alignment = .centerY
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        hudBackdrop.addSubview(leftStack)
        hudBackdrop.addSubview(centerStack)
        hudBackdrop.addSubview(rightStack)
        hudBackdrop.addSubview(separator)

        let centerConstraint = centerStack.centerXAnchor.constraint(equalTo: hudBackdrop.centerXAnchor)
        centerConstraint.priority = .defaultHigh

        NSLayoutConstraint.activate([
            leftStack.leadingAnchor.constraint(equalTo: hudBackdrop.leadingAnchor, constant: 34),
            leftStack.centerYAnchor.constraint(equalTo: hudBackdrop.centerYAnchor),

            centerConstraint,
            centerStack.leadingAnchor.constraint(greaterThanOrEqualTo: leftStack.trailingAnchor, constant: 6),
            centerStack.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -6),
            centerStack.centerYAnchor.constraint(equalTo: hudBackdrop.centerYAnchor),

            rightStack.trailingAnchor.constraint(equalTo: hudBackdrop.trailingAnchor, constant: -10),
            rightStack.centerYAnchor.constraint(equalTo: hudBackdrop.centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: hudBackdrop.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: hudBackdrop.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: hudBackdrop.bottomAnchor)
        ])
    }

    private func positionDefaultFrame() {
        if !window.setFrameUsingName("Prompt") {
            snapToCamera(preserveSize: false)
        }
        window.setFrameAutosaveName("Prompt")
    }

    private func observeScrollBounds() {
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipViewDidScroll),
            name: NSView.boundsDidChangeNotification,
            object: scroll.contentView
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Public Updates

    func update(text: String, settings newSettings: PrompterSettings, scriptChanged: Bool = false) {
        let oldSettings = self.settings
        let oldText = self.rawText
        let oldRatio = currentProgressRatio()

        // Capture exclusion toggle requires ordering out & back in for macOS capture APIs to refresh immediately
        let affinity: NSWindow.SharingType = newSettings.excludeFromCapture ? .none : .readOnly
        if window.sharingType != affinity {
            let wasVisible = isVisible
            if wasVisible { window.orderOut(nil) }
            window.sharingType = affinity
            if wasVisible { window.orderFrontRegardless() }
        }

        window.alphaValue = newSettings.opacity
        window.ignoresMouseEvents = newSettings.clickThrough
        clickThroughPill.isHidden = !newSettings.clickThrough

        let themeChanged = newSettings.theme != oldSettings.theme
        let textChanged = text != oldText
        let renderChanged = textChanged
            || newSettings.fontSize != oldSettings.fontSize
            || newSettings.lineHeightMultiple != oldSettings.lineHeightMultiple
            || newSettings.alignment != oldSettings.alignment
            || newSettings.theme != oldSettings.theme
            || newSettings.parseMarkup != oldSettings.parseMarkup
        let geometryChanged = renderChanged
            || newSettings.horizontalMargin != oldSettings.horizontalMargin
            || newSettings.guidePosition != oldSettings.guidePosition

        self.rawText = text
        self.settings = newSettings

        if themeChanged || window.backgroundColor == nil {
            applyTheme(newSettings.theme)
        }

        mirrorContainer.mirrorHorizontal = newSettings.mirrorHorizontal
        mirrorContainer.mirrorVertical = newSettings.mirrorVertical
        stageView.edgeFadeEnabled = newSettings.edgeFade

        guideView.isHidden = !newSettings.showReadingGuide
        guideView.guideRatio = CGFloat(newSettings.guidePosition)
        guideView.bandHeight = CGFloat(newSettings.fontSize * newSettings.lineHeightMultiple * 1.12)
        guideView.bandColor = newSettings.theme.guideBandColor
        guideView.accentColor = newSettings.theme.guideAccentColor

        speedValueLabel.stringValue = "\(Int(newSettings.speed.rounded()))"
        mirrorButton.contentTintColor = newSettings.mirrorHorizontal ? newSettings.theme.guideAccentColor : nil
        clickThroughButton.contentTintColor = newSettings.clickThrough ? .systemOrange : nil
        voiceBadge.isHidden = !newSettings.voiceActivated

        if renderChanged {
            let rendered = ScriptParser.render(text: text, settings: newSettings)
            cues = rendered.cues
            reader.textStorage?.setAttributedString(rendered.attributedString)
        }

        if geometryChanged {
            recomputeLayoutAndInsets(
                preserveRatio: (scriptChanged || textChanged) ? nil : oldRatio
            )
        }

        if scriptChanged {
            stop()
            reset()
        } else if textChanged {
            if text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) == nil {
                stop()
                hide()
            } else {
                // Keep reading position smoothly clamped if user makes live edits
                position = min(max(position, minScrollY), maxScrollY)
                moveScroll(to: position)
            }
        }

        refreshHUDState()
        updateHUDVisibility(animated: false)
        notifyStateChange()
    }

    func updateVoiceState(level: Double, isSpeaking: Bool) {
        isVoiceSpeaking = isSpeaking
        guard settings.voiceActivated else { return }
        if isSpeaking {
            voiceDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            voiceLabel.stringValue = "收音中"
        } else {
            voiceDot.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.75).cgColor
            voiceLabel.stringValue = isPlaying ? "待说话" : "声控"
        }
    }

    func show() {
        guard rawText.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil else { return }
        window.orderFrontRegardless()
        window.layoutIfNeeded()
        recomputeLayoutAndInsets(preserveRatio: currentProgressRatio())
        updateHUDVisibility(animated: false)
        notifyStateChange()
    }

    func hide() {
        stop()
        window.orderOut(nil)
        notifyStateChange()
    }

    func toggleVisibility() {
        if isVisible { hide() } else { show() }
    }

    @objc func togglePlayback() {
        guard isVisible else { return }

        if isCountingDown {
            cancelCountdown()
            notifyStateChange()
            return
        }

        if isPlaying {
            stop()
            return
        }

        recomputeLayoutAndInsets(preserveRatio: currentProgressRatio())
        if position >= maxScrollY - 1 {
            reset()
        }
        guard maxScrollY > minScrollY + 0.5 else { return }

        if settings.countdownSeconds > 0 {
            startCountdown(seconds: settings.countdownSeconds)
        } else {
            beginScrolling()
        }
    }

    @objc func reset() {
        cancelCountdown()
        position = minScrollY
        moveScroll(to: position)
        refreshHUDState()
        notifyStateChange()
    }

    func seek(toProgress ratio: Double) {
        let clamped = min(max(ratio, 0), 1)
        position = minScrollY + CGFloat(clamped) * max(0, maxScrollY - minScrollY)
        moveScroll(to: position)
        refreshHUDState()
        notifyStateChange()
    }

    func jumpToCue(at index: Int) {
        guard cueYPositions.indices.contains(index) else { return }
        position = min(max(cueYPositions[index], minScrollY), maxScrollY)
        moveScroll(to: position)
        refreshHUDState()
        notifyStateChange()
    }

    @objc func jumpPreviousCue() {
        guard isVisible else { return }
        if !cueYPositions.isEmpty {
            // Find the last cue strictly above current position (with a 18pt grace threshold so pressing back jumps to prior section)
            let threshold = position - 18
            if let target = cueYPositions.last(where: { $0 < threshold }) {
                position = min(max(target, minScrollY), maxScrollY)
                moveScroll(to: position)
                refreshHUDState()
                notifyStateChange()
                return
            }
            reset()
            return
        }

        // Fallback without chapter markers: rewind ~4 seconds of scroll distance
        let step = CGFloat(max(80, settings.speed * 4.0))
        position = max(minScrollY, position - step)
        moveScroll(to: position)
        refreshHUDState()
        notifyStateChange()
    }

    @objc func jumpNextCue() {
        guard isVisible else { return }
        if !cueYPositions.isEmpty {
            let threshold = position + 18
            if let target = cueYPositions.first(where: { $0 > threshold }) {
                position = min(max(target, minScrollY), maxScrollY)
                moveScroll(to: position)
                refreshHUDState()
                notifyStateChange()
                return
            }
            position = maxScrollY
            moveScroll(to: position)
            refreshHUDState()
            notifyStateChange()
            return
        }

        // Fallback without chapter markers: forward ~4 seconds of scroll distance
        let step = CGFloat(max(80, settings.speed * 4.0))
        position = min(maxScrollY, position + step)
        moveScroll(to: position)
        refreshHUDState()
        notifyStateChange()
    }

    /// Snaps the prompter window directly below the webcam at top-center of the active screen.
    func snapToCamera(preserveSize: Bool = true) {
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let targetWidth: CGFloat
        let targetHeight: CGFloat
        if preserveSize {
            targetWidth = min(max(window.frame.width, 460), min(760, visible.width - 40))
            targetHeight = min(max(window.frame.height, 210), min(320, visible.height * 0.42))
        } else {
            targetWidth = min(640, visible.width - 60)
            targetHeight = 250
        }

        let originX = visible.midX - targetWidth / 2
        let originY = visible.maxY - targetHeight - 6
        let targetFrame = NSRect(x: originX, y: originY, width: targetWidth, height: targetHeight)
        window.setFrame(targetFrame, display: true, animate: isVisible)
        window.layoutIfNeeded()
        recomputeLayoutAndInsets(preserveRatio: currentProgressRatio())
    }

    // MARK: - Countdown & Scroll Engine

    private func startCountdown(seconds: Int) {
        cancelCountdown()
        countdownRemaining = seconds
        countdownView.update(seconds: seconds, accent: settings.theme.guideAccentColor)
        refreshPlayButton()
        notifyStateChange()

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.countdownTick()
            }
        }
        countdownTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func countdownTick() {
        countdownRemaining -= 1
        if countdownRemaining > 0 {
            countdownView.update(seconds: countdownRemaining, accent: settings.theme.guideAccentColor)
            notifyStateChange()
        } else {
            cancelCountdown()
            beginScrolling()
        }
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownRemaining = 0
        countdownView.update(seconds: 0, accent: settings.theme.guideAccentColor)
        refreshPlayButton()
    }

    private func beginScrolling() {
        position = scroll.contentView.bounds.minY
        lastTick = ProcessInfo.processInfo.systemUptime
        velocityFactor = 0.15

        if #available(macOS 14.0, *) {
            let link = window.displayLink(target: self, selector: #selector(displayLinkStep(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.advanceFrame()
                }
            }
            fallbackTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        refreshPlayButton()
        updateHUDVisibility(animated: true)
        notifyStateChange()
    }

    @available(macOS 14.0, *)
    @objc private func displayLinkStep(_ sender: CADisplayLink) {
        advanceFrame()
    }

    private func advanceFrame() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(0.06, max(0, now - lastTick))
        lastTick = now

        // Sync seamlessly if the user manually scrolled with wheel / trackpad
        let currentClipY = scroll.contentView.bounds.minY
        if abs(position - currentClipY) > 2.5 {
            position = currentClipY
        }

        let hoverPaused = settings.pauseOnHover && isPointerInReadingZone
        let voiceHold = settings.voiceActivated && !isVoiceSpeaking
        let shouldMove = !hoverPaused && !voiceHold

        if shouldMove {
            velocityFactor = min(1.0, velocityFactor + elapsed * 7.5)
        } else {
            velocityFactor = max(0.0, velocityFactor - elapsed * 5.0)
        }

        if velocityFactor > 0.001 {
            position = min(maxScrollY, position + CGFloat(elapsed * settings.speed * velocityFactor))
            moveScroll(to: position)
        }

        refreshHUDState()

        if position >= maxScrollY - 0.5 {
            if settings.loopPlayback {
                position = minScrollY
                velocityFactor = 0.15
                moveScroll(to: position)
                refreshHUDState()
            } else {
                stop()
            }
        }
    }

    func stop() {
        let wasActive = isPlaying || isCountingDown
        cancelCountdown()

        if #available(macOS 14.0, *) {
            if let link = displayLink as? CADisplayLink {
                link.invalidate()
            }
        }
        displayLink = nil

        fallbackTimer?.invalidate()
        fallbackTimer = nil
        velocityFactor = 0

        refreshPlayButton()
        updateHUDVisibility(animated: true)
        if wasActive {
            notifyStateChange()
        }
    }

    // MARK: - Layout & Eye-Line Scroll Geometry

    private func recomputeLayoutAndInsets(preserveRatio: Double?) {
        let viewportHeight = max(80, scroll.bounds.height)
        let viewportWidth = max(120, scroll.bounds.width)
        let clampedMargin = min(CGFloat(settings.horizontalMargin), max(12, viewportWidth * 0.36))

        reader.textContainerInset = NSSize(width: clampedMargin, height: 0)
        reader.frame.size.width = viewportWidth
        reader.textContainer?.containerSize = NSSize(
            width: max(60, viewportWidth - clampedMargin * 2),
            height: CGFloat.greatestFiniteMagnitude
        )

        if let container = reader.textContainer {
            reader.layoutManager?.ensureLayout(for: container)
            let usedRect = reader.layoutManager?.usedRect(for: container) ?? .zero
            let docHeight = max(usedRect.height + 8, CGFloat(settings.fontSize * settings.lineHeightMultiple))
            reader.frame = NSRect(x: 0, y: 0, width: viewportWidth, height: docHeight)
        }

        let estimatedLineHalf = CGFloat(settings.fontSize * 0.62)
        let guideY = viewportHeight * CGFloat(settings.guidePosition)
        let topPad = max(24, guideY - estimatedLineHalf)
        let bottomPad = max(24, viewportHeight - guideY - estimatedLineHalf)

        scroll.contentInsets = NSEdgeInsets(top: topPad, left: 0, bottom: bottomPad, right: 0)
        minScrollY = -topPad
        maxScrollY = max(minScrollY, reader.frame.height - viewportHeight + bottomPad)

        recomputeCuePositions(guideY: guideY)

        if let ratio = preserveRatio {
            let clamped = min(max(ratio, 0), 1)
            position = minScrollY + CGFloat(clamped) * max(0, maxScrollY - minScrollY)
        } else {
            position = minScrollY
        }
        moveScroll(to: position)
        refreshHUDState()
    }

    private func recomputeCuePositions(guideY: CGFloat) {
        let utf16Length = reader.string.utf16.count
        guard utf16Length > 0, let layoutManager = reader.layoutManager, let container = reader.textContainer else {
            cueYPositions = []
            progressBar.cueRatios = []
            return
        }

        let totalRange = max(0, maxScrollY - minScrollY)
        var yPositions: [CGFloat] = []
        var ratios: [Double] = []

        for cue in cues {
            let safeLoc = min(max(0, cue.characterLocation), utf16Length - 1)
            let charRange = NSRange(location: safeLoc, length: 1)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            let targetY = (rect.minY + reader.textContainerOrigin.y) - guideY + rect.height * 0.5
            let clampedY = min(max(targetY, minScrollY), maxScrollY)
            yPositions.append(clampedY)
            if totalRange > 0.5 {
                ratios.append(Double((clampedY - minScrollY) / totalRange))
            }
        }

        cueYPositions = yPositions
        progressBar.cueRatios = ratios
    }

    private func moveScroll(to y: CGFloat) {
        isAdjustingScroll = true
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
        isAdjustingScroll = false
    }

    private func notifyStateChange() {
        guard isInitialized else { return }
        callbacks.onStateChange()
    }

    private func currentProgressRatio() -> Double {
        let total = maxScrollY - minScrollY
        guard total > 0.5 else { return 0 }
        return min(max(Double((position - minScrollY) / total), 0), 1)
    }

    private func currentCueIndex() -> Int? {
        guard !cueYPositions.isEmpty else { return nil }
        let threshold = position + 24
        var active: Int?
        for (idx, cueY) in cueYPositions.enumerated() where cueY <= threshold {
            active = idx
        }
        return active ?? 0
    }

    // MARK: - Theme, Hover & HUD State

    private func applyTheme(_ theme: PrompterTheme) {
        window.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        window.backgroundColor = theme.backgroundColor
        hudBackdrop.layer?.backgroundColor = theme.backgroundColor.withAlphaComponent(0.90).cgColor
        progressBar.accentColor = theme.guideAccentColor
        progressBar.trackColor = theme.textColor.withAlphaComponent(0.16)
        speedValueLabel.textColor = theme.textColor.withAlphaComponent(0.85)
        timeLabel.textColor = theme.textColor.withAlphaComponent(0.75)
        fontDownButton.contentTintColor = theme.textColor.withAlphaComponent(0.85)
        fontUpButton.contentTintColor = theme.textColor.withAlphaComponent(0.85)
    }

    private func handleHover(inside: Bool, point: NSPoint) {
        isPointerInside = inside
        // Reading zone excludes the top 38pt HUD strip and bottom 20pt progress bar so clicking controls never triggers hover-pause awkwardly
        isPointerInReadingZone = inside && point.y > 20 && point.y < (rootView.bounds.height - 38)
        updateHUDVisibility(animated: true)
    }

    private func updateHUDVisibility(animated: Bool) {
        let shouldFade = settings.autoHideToolbar && isPlaying && !isPointerInside && !isCountingDown
        let targetAlpha: CGFloat = shouldFade ? 0.08 : 1.0
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                hudBackdrop.animator().alphaValue = targetAlpha
            }
        } else {
            hudBackdrop.alphaValue = targetAlpha
        }
    }

    private func refreshPlayButton() {
        let title: String
        let symbol: String
        if isCountingDown {
            title = "取消倒计时"
            symbol = "xmark.circle.fill"
        } else if isPlaying {
            title = "暂停 (⌥⌘S)"
            symbol = "pause.fill"
        } else {
            title = "播放 (⌥⌘S)"
            symbol = "play.fill"
        }
        playButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        playButton.contentTintColor = (isPlaying || isCountingDown) ? settings.theme.guideAccentColor : nil
        playButton.toolTip = title
        playButton.setAccessibilityLabel(title)
    }

    private func refreshHUDState() {
        let ratio = currentProgressRatio()
        progressBar.progress = ratio

        let remainingDist = max(0, maxScrollY - position)
        let remainingSec = settings.speed > 0 ? Double(remainingDist) / settings.speed : 0
        let roundedSec = Int(remainingSec.rounded())
        if roundedSec != lastReportedTime {
            lastReportedTime = roundedSec
            timeLabel.stringValue = ScriptMetrics.formatDuration(remainingSec)
        }

        // Notify parent model smoothly at 1% progress buckets or second ticks so editor footer stays live without 120Hz SwiftUI churn
        let bucket = Int((ratio * 100).rounded())
        if bucket != lastReportedProgressBucket {
            lastReportedProgressBucket = bucket
            notifyStateChange()
        }
    }

    // MARK: - NSWindowDelegate & Scroll Observer

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    func windowDidResize(_ notification: Notification) {
        guard isInitialized else { return }
        recomputeLayoutAndInsets(preserveRatio: currentProgressRatio())
    }

    @objc private func clipViewDidScroll() {
        guard isInitialized, !isAdjustingScroll else { return }
        let y = scroll.contentView.bounds.minY
        if !isPlaying {
            position = min(max(y, minScrollY), maxScrollY)
            refreshHUDState()
        }
    }

    // MARK: - Button Actions

    @objc private func handleSnapCamera() { snapToCamera(preserveSize: true) }
    @objc private func handleToggleMirror() { callbacks.onToggleMirrorHorizontal() }
    @objc private func handleToggleClickThrough() { callbacks.onToggleClickThrough() }
    @objc private func decreaseSpeed() { callbacks.onAdjustSpeed(-6) }
    @objc private func increaseSpeed() { callbacks.onAdjustSpeed(6) }
    @objc private func decreaseFont() { callbacks.onAdjustFontSize(-4) }
    @objc private func increaseFont() { callbacks.onAdjustFontSize(4) }

    // MARK: - Button Helpers

    private func configureIconButton(
        _ button: NSButton,
        symbol: String,
        tooltip: String,
        action: Selector,
        width: CGFloat = 24
    ) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: width).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    private func configureTextButton(_ button: NSButton, title: String, tooltip: String, action: Selector) {
        button.title = title
        button.font = .systemFont(ofSize: 11.5, weight: .semibold)
        button.isBordered = false
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
    }
}
