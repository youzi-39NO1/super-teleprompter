import AVFoundation
import Foundation

enum VoiceGateStatus: Equatable {
    case idle
    case listening
    case permissionDenied
    case unavailable(String)
}

private final class AtomicBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ value: T) {
        self.storage = value
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

@MainActor
final class VoiceGate {
    private var engine: AVAudioEngine?
    private let sensitivityBox = AtomicBox<Double>(0.55)
    private let lastDispatchBox = AtomicBox<TimeInterval>(0)
    private var hangoverUntil: TimeInterval = 0
    private var hangoverTimer: Timer?
    private var isRequestingPermission = false

    private(set) var status: VoiceGateStatus = .idle
    private(set) var level: Double = 0
    private(set) var isSpeaking = false

    var onUpdate: ((Double, Bool, VoiceGateStatus) -> Void)?

    var sensitivity: Double {
        get { sensitivityBox.value }
        set { sensitivityBox.value = min(max(newValue, 0.05), 0.95) }
    }

    /// Maps sensitivity (0.05...0.95) to a normalized dB threshold (higher sensitivity -> lower threshold).
    var normalizedThreshold: Double {
        // sensitivity 0.95 -> threshold 0.08 (~ -55 dB)
        // sensitivity 0.55 -> threshold 0.30 (~ -42 dB)
        // sensitivity 0.05 -> threshold 0.65 (~ -21 dB)
        let s = sensitivityBox.value
        return max(0.06, min(0.72, 0.68 - s * 0.63))
    }

    func start() {
        guard engine == nil, !isRequestingPermission else { return }

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startEngine()
        case .notDetermined:
            isRequestingPermission = true
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isRequestingPermission = false
                    if granted {
                        self.startEngine()
                    } else {
                        self.setStatus(.permissionDenied)
                    }
                }
            }
        case .denied, .restricted:
            setStatus(.permissionDenied)
        @unknown default:
            setStatus(.unavailable("无法访问麦克风权限"))
        }
    }

    func stop() {
        hangoverTimer?.invalidate()
        hangoverTimer = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
        }
        level = 0
        isSpeaking = false
        hangoverUntil = 0
        if status == .listening {
            status = .idle
        }
        onUpdate?(level, isSpeaking, status)
    }

    private func startEngine() {
        let newEngine = AVAudioEngine()
        let inputNode = newEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        guard format.channelCount > 0, format.sampleRate > 0 else {
            setStatus(.unavailable("未检测到可用麦克风输入"))
            return
        }

        let lastDispatchBox = self.lastDispatchBox
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastDispatchBox.value < 0.032 { return }
            lastDispatchBox.value = now

            let normalized = Self.computeNormalizedLevel(buffer: buffer)
            Task { @MainActor [weak self] in
                self?.handleSample(normalizedLevel: normalized, timestamp: now)
            }
        }

        do {
            newEngine.prepare()
            try newEngine.start()
            engine = newEngine
            status = .listening
            startHangoverTimer()
            onUpdate?(level, isSpeaking, status)
        } catch {
            inputNode.removeTap(onBus: 0)
            setStatus(.unavailable("无法启动麦克风：\(error.localizedDescription)"))
        }
    }

    private func startHangoverTimer() {
        hangoverTimer?.invalidate()
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkHangoverExpiry()
            }
        }
        hangoverTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func handleSample(normalizedLevel: Double, timestamp: TimeInterval) {
        guard engine != nil else { return }
        // Exponential smoothing for visually stable meter & reliable triggering
        let alpha = normalizedLevel > level ? 0.45 : 0.22
        level = level * (1 - alpha) + normalizedLevel * alpha

        if level >= normalizedThreshold {
            // 0.65s hangover keeps natural pauses between clauses flowing smoothly
            hangoverUntil = timestamp + 0.65
            isSpeaking = true
        } else if timestamp >= hangoverUntil {
            isSpeaking = false
        }

        onUpdate?(level, isSpeaking, status)
    }

    private func checkHangoverExpiry() {
        guard engine != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if isSpeaking && now >= hangoverUntil {
            isSpeaking = false
            level *= 0.6
            onUpdate?(level, isSpeaking, status)
        }
    }

    private func setStatus(_ newStatus: VoiceGateStatus) {
        status = newStatus
        level = 0
        isSpeaking = false
        onUpdate?(level, isSpeaking, status)
    }

    private nonisolated static func computeNormalizedLevel(buffer: AVAudioPCMBuffer) -> Double {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }

        let samples = channelData[0]
        var sumSquares: Float = 0
        for i in 0..<frameLength {
            let s = samples[i]
            sumSquares += s * s
        }
        let rms = sqrt(sumSquares / Float(frameLength))
        let db = 20.0 * log10(max(Double(rms), 1e-6))
        // Map -60 dB ... -6 dB into 0.0 ... 1.0
        let normalized = (db + 60.0) / 54.0
        return min(max(normalized, 0.0), 1.0)
    }
}
