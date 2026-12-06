import AppKit

final class Pattern: NSView {
    private var phase = false

    override var isFlipped: Bool { true }

    func advance() {
        phase.toggle()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let colors: [NSColor] = [
            NSColor(srgbRed: 0.10, green: 0.40, blue: 0.63, alpha: 1),
            NSColor(srgbRed: 0.12, green: 0.57, blue: 0.37, alpha: 1),
        ]
        for row in 0 ..< 9 {
            for column in 0 ..< 18 {
                colors[(row + column + (phase ? 1 : 0)) % colors.count].setFill()
                NSRect(x: column * 40, y: row * 40, width: 40, height: 40).fill()
            }
        }
    }
}

func makeWindow(frame: NSRect, color: NSColor, text: String) -> NSWindow {
    let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = color
    window.hasShadow = false
    let label = NSTextField(labelWithString: text)
    label.font = .monospacedSystemFont(ofSize: 24, weight: .bold)
    label.textColor = .white
    label.sizeToFit()
    label.frame.origin = CGPoint(x: (frame.width - label.frame.width) / 2, y: (frame.height - label.frame.height) / 2)
    window.contentView?.addSubview(label)
    return window
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
guard let screen = NSScreen.screens.first else { fatalError("No display") }
let visible = screen.visibleFrame
let frame = NSRect(x: visible.midX - 360, y: visible.midY - 180, width: 720, height: 360)
let background = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
background.hasShadow = false
background.level = .floating
let pattern = Pattern(frame: NSRect(origin: .zero, size: frame.size))
background.contentView = pattern

let overlayColor = NSColor(srgbRed: 0.90, green: 0.03, blue: 0.66, alpha: 1)
let control = makeWindow(frame: NSRect(x: frame.minX + 40, y: frame.minY + 110, width: 280, height: 140), color: overlayColor, text: "CONTROL")
let protected = makeWindow(frame: NSRect(x: frame.minX + 400, y: frame.minY + 110, width: 280, height: 140), color: overlayColor, text: "PROTECTED")
control.level = .floating
protected.level = .floating
protected.sharingType = CommandLine.arguments.contains("--unprotected") ? .readOnly : .none

background.orderFrontRegardless()
control.orderFrontRegardless()
if !CommandLine.arguments.contains("--hidden") {
    protected.orderFrontRegardless()
}
signal(SIGUSR1, SIG_IGN)
let toggle = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
toggle.setEventHandler {
    if protected.isVisible {
        protected.orderOut(nil)
    } else {
        protected.orderFrontRegardless()
    }
}
toggle.resume()
let left = Int(frame.minX)
let top = Int(screen.frame.maxY - frame.maxY)
let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
print("region=\(left),\(top),720,360 display=\(display?.uint32Value ?? 0) scale=\(screen.backingScaleFactor) title=\(screen.localizedName)")
fflush(stdout)

Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    MainActor.assumeIsolated { pattern.advance() }
}
app.run()
