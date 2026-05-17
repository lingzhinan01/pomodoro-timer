import Cocoa
import AVFoundation

// MARK: - Constants

private let winW: CGFloat = 380
private let winH: CGFloat = 500

// MARK: - Theme

enum Theme: CaseIterable {
    case tomato, ocean, forest, lavender, sunset, midnight

    var name: String {
        switch self {
        case .tomato: return "tomato"
        case .ocean: return "ocean"
        case .forest: return "forest"
        case .lavender: return "lavender"
        case .sunset: return "sunset"
        case .midnight: return "midnight"
        }
    }

    var color: NSColor {
        switch self {
        case .tomato:    return NSColor(red: 0.91, green: 0.30, blue: 0.24, alpha: 1)
        case .ocean:     return NSColor(red: 0.20, green: 0.60, blue: 0.86, alpha: 1)
        case .forest:    return NSColor(red: 0.18, green: 0.80, blue: 0.44, alpha: 1)
        case .lavender:  return NSColor(red: 0.61, green: 0.35, blue: 0.71, alpha: 1)
        case .sunset:    return NSColor(red: 0.90, green: 0.49, blue: 0.13, alpha: 1)
        case .midnight:  return NSColor(red: 0.17, green: 0.24, blue: 0.31, alpha: 1)
        }
    }
}

// MARK: - App Delegate

let app = NSApplication.shared
app.setActivationPolicy(.regular)

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let vc = PomodoroViewController()
        window = NSWindow(contentViewController: vc)
        window.title = "Pomodoro"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: winW, height: winH))
        window.center()
        window.isMovableByWindowBackground = true
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedWhite: 0.96, alpha: 1)
        window.makeKeyAndOrderFront(nil)
    }
}

let delegate = AppDelegate()
app.delegate = delegate

// MARK: - Colored Progress Bar

class ColoredProgressBar: NSView {
    var progress: Double = 1.0 { didSet { needsDisplay = true } }
    var fillColor: NSColor = Theme.tomato.color

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4)
        NSColor(calibratedWhite: 0.88, alpha: 1).setFill()
        bgPath.fill()

        let fillWidth = bounds.width * CGFloat(progress)
        if fillWidth > 4 {
            let fillRect = NSRect(x: 0, y: 0, width: fillWidth, height: bounds.height)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 4, yRadius: 4)
            fillColor.setFill()
            fillPath.fill()
        }
    }
}

// MARK: - Sound Generator

class SoundGenerator {
    private var player: AVAudioPlayer?

    init() {
        if let cached = Self.cachedData() {
            player = try? AVAudioPlayer(data: cached)
        } else {
            let wav = Self.generateWAV()
            player = try? AVAudioPlayer(data: wav)
        }
        player?.prepareToPlay()
    }

    func play() {
        player?.currentTime = 0
        player?.play()
    }

    private static func cachedData() -> Data? {
        let url = soundURL()
        guard let data = try? Data(contentsOf: url) else { return nil }
        return data
    }

    private static func generateWAV() -> Data {
        let sampleRate = 44100.0
        let duration = 1.5
        let numSamples = Int(sampleRate * duration)
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let bytesPerSample = Int(bitsPerSample / 8)
        let dataSize = UInt32(numSamples * Int(numChannels) * bytesPerSample)

        var wav = Data(capacity: 44 + Int(dataSize))

        // RIFF header
        wav.append(contentsOf: "RIFF".utf8)
        writeLE(UInt32(36 + dataSize), to: &wav)
        wav.append(contentsOf: "WAVE".utf8)

        // fmt chunk
        wav.append(contentsOf: "fmt ".utf8)
        writeLE(UInt32(16), to: &wav)         // chunk size
        writeLE(UInt16(1), to: &wav)           // PCM format
        writeLE(numChannels, to: &wav)
        writeLE(UInt32(sampleRate), to: &wav)
        writeLE(UInt32(sampleRate * Double(numChannels) * Double(bytesPerSample)), to: &wav)
        writeLE(UInt16(numChannels * UInt16(bytesPerSample)), to: &wav) // block align
        writeLE(bitsPerSample, to: &wav)

        // data chunk
        wav.append(contentsOf: "data".utf8)
        writeLE(dataSize, to: &wav)

        // Major chord arpeggio (C-E-G)
        for i in 0..<numSamples {
            let t = Double(i) / sampleRate
            let envelope = exp(-t * 2.5)
            var sample = 0.0

            if t < 0.4 {
                sample = sin(2 * .pi * 523.25 * t) * envelope
            } else if t < 0.8 {
                sample = sin(2 * .pi * 659.25 * t) * envelope
            } else {
                sample = sin(2 * .pi * 783.99 * t) * envelope
            }

            let intSample = Int16(max(-32768, min(32767, sample * 20000)))
            var val = intSample
            withUnsafeBytes(of: &val) { wav.append(contentsOf: $0) }
        }

        // Cache to disk
        try? wav.write(to: soundURL())
        return wav
    }

    private static func soundURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Pomodoro")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("chime.wav")
    }

    private static func writeLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }
}

// MARK: - View Controller

class PomodoroViewController: NSViewController {
    private var totalSeconds = 30 * 60
    private var remaining = 30 * 60
    private var timer: Timer?
    private var sessions = 0
    private var theme = Theme.tomato
    private let chime = SoundGenerator()

    private let timeLabel = NSTextField(labelWithString: "30:00")
    private let progressBar = ColoredProgressBar()
    private let startBtn = NSButton()
    private let resetBtn = NSTextField(labelWithString: "")
    private let sessionLabel = NSTextField(labelWithString: "已完成: 0 个")
    private var modeButtons: [NSButton] = []
    private var themeDots: [NSButton] = []
    private var activeModeBtn: NSButton?

    private var isRunning: Bool { timer != nil }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Lifecycle

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(calibratedWhite: 0.96, alpha: 1).cgColor
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildTitle()
        buildThemeDots()
        buildModeButtons()
        buildTimerDisplay()
        buildButtons()
        buildSessionLabel()
        updateDisplay()
    }

    // MARK: - UI Builders

    private func buildTitle() {
        let title = NSTextField(labelWithString: "🍅 Pomodoro")
        title.font = NSFont.systemFont(ofSize: 24, weight: .bold)
        title.alignment = .center
        title.frame = NSRect(x: 0, y: 438, width: winW, height: 34)
        view.addSubview(title)
    }

    private func buildThemeDots() {
        let dotSize: CGFloat = 20, gap: CGFloat = 12
        let totalW = CGFloat(Theme.allCases.count) * dotSize + CGFloat(Theme.allCases.count - 1) * gap
        var x = (winW - totalW) / 2

        for t in Theme.allCases {
            let dot = NSButton(frame: NSRect(x: x, y: 398, width: dotSize, height: dotSize))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = dotSize / 2
            dot.layer?.backgroundColor = t.color.cgColor
            dot.isBordered = false
            dot.title = ""
            dot.target = self
            dot.action = #selector(themeClicked(_:))
            dot.toolTip = t.name
            view.addSubview(dot)
            themeDots.append(dot)
            x += dotSize + gap
        }
        if let first = themeDots.first { highlightThemeDot(first) }
    }

    private func buildModeButtons() {
        let minutes = [25, 30, 5, 15]
        let btnW: CGFloat = 72, btnH: CGFloat = 30, gap: CGFloat = 8
        let totalW = CGFloat(minutes.count) * btnW + CGFloat(minutes.count - 1) * gap
        var x = (winW - totalW) / 2

        for min in minutes {
            let btn = NSButton(frame: NSRect(x: x, y: 348, width: btnW, height: btnH))
            btn.title = "\(min) 分钟"
            btn.bezelStyle = .roundRect
            btn.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            btn.target = self
            btn.action = #selector(modeClicked(_:))
            btn.tag = min
            view.addSubview(btn)
            modeButtons.append(btn)
            if min == 30 { setButtonActive(btn); activeModeBtn = btn }
            else         { setButtonInactive(btn) }
            x += btnW + gap
        }
    }

    private func buildTimerDisplay() {
        timeLabel.frame = NSRect(x: 0, y: 258, width: winW, height: 72)
        timeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 58, weight: .bold)
        timeLabel.alignment = .center
        timeLabel.textColor = NSColor(calibratedWhite: 0.15, alpha: 1)
        timeLabel.drawsBackground = false
        view.addSubview(timeLabel)

        progressBar.frame = NSRect(x: 55, y: 238, width: 270, height: 10)
        progressBar.fillColor = theme.color
        progressBar.progress = 1.0
        view.addSubview(progressBar)
    }

    private func buildButtons() {
        startBtn.frame = NSRect(x: 115, y: 160, width: 150, height: 42)
        startBtn.title = "▶  开始专注"
        startBtn.bezelStyle = .rounded
        startBtn.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        startBtn.target = self
        startBtn.action = #selector(startStop)
        startBtn.isBordered = false
        startBtn.wantsLayer = true
        startBtn.layer?.cornerRadius = 21
        startBtn.layer?.backgroundColor = theme.color.cgColor
        if let attr = startBtn.attributedTitle.mutableCopy() as? NSMutableAttributedString {
            attr.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: 0, length: attr.length))
            startBtn.attributedTitle = attr
        }
        view.addSubview(startBtn)

        resetBtn.frame = NSRect(x: 150, y: 110, width: 80, height: 32)
        resetBtn.stringValue = "↺ 重置"
        resetBtn.isBordered = false
        resetBtn.font = NSFont.systemFont(ofSize: 13)
        resetBtn.textColor = NSColor.secondaryLabelColor
        resetBtn.alignment = .center
        resetBtn.isSelectable = true
        // Overlay transparent button for click handling
        let resetOverlay = NSButton(frame: resetBtn.frame)
        resetOverlay.title = ""
        resetOverlay.isBordered = false
        resetOverlay.target = self
        resetOverlay.action = #selector(resetTimer)
        view.addSubview(resetBtn)
        view.addSubview(resetOverlay)
    }

    private func buildSessionLabel() {
        sessionLabel.frame = NSRect(x: 0, y: 52, width: winW, height: 22)
        sessionLabel.font = NSFont.systemFont(ofSize: 12)
        sessionLabel.alignment = .center
        sessionLabel.textColor = NSColor.secondaryLabelColor
        view.addSubview(sessionLabel)
    }

    // MARK: - Actions

    @objc private func startStop() {
        if isRunning { stopTimer() } else { startTimer() }
    }

    @objc private func resetTimer() {
        stopTimer()
        remaining = totalSeconds
        updateDisplay()
    }

    @objc private func modeClicked(_ sender: NSButton) {
        guard sender !== activeModeBtn else { return }
        if let prev = activeModeBtn { setButtonInactive(prev) }
        setButtonActive(sender)
        activeModeBtn = sender

        totalSeconds = sender.tag * 60
        stopTimer()
        remaining = totalSeconds
        updateDisplay()
    }

    @objc private func themeClicked(_ sender: NSButton) {
        guard let idx = themeDots.firstIndex(of: sender), idx < Theme.allCases.count else { return }
        let t = Theme.allCases[idx]
        guard t != theme else { return }
        theme = t

        highlightThemeDot(sender)

        progressBar.fillColor = theme.color
        startBtn.layer?.backgroundColor = theme.color.cgColor
        if let prev = activeModeBtn { setButtonActive(prev) }
    }

    // MARK: - Theme Dot Highlight

    private func highlightThemeDot(_ dot: NSButton) {
        for d in themeDots {
            d.layer?.borderWidth = 0
            d.layer?.borderColor = nil
        }
        dot.layer?.borderWidth = 2.5
        dot.layer?.borderColor = NSColor.selectedTextBackgroundColor.cgColor
    }

    // MARK: - Button Styling

    private func setButtonActive(_ btn: NSButton) {
        btn.contentTintColor = .white
        btn.bezelColor = theme.color
    }

    private func setButtonInactive(_ btn: NSButton) {
        btn.contentTintColor = .controlTextColor
        btn.bezelColor = NSColor.controlColor
    }

    // MARK: - Timer

    private func startTimer() {
        startBtn.title = "⏸  暂停"
        startBtn.layer?.backgroundColor = NSColor(calibratedWhite: 0.4, alpha: 1).cgColor
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func stopTimer() {
        startBtn.title = "▶  开始专注"
        startBtn.layer?.backgroundColor = theme.color.cgColor
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        if remaining == 0 {
            stopTimer()
            sessions += 1
            sessionLabel.stringValue = "已完成: \(sessions) 个番茄"
            chime.play()
            return
        }
        remaining -= 1
        updateDisplay()
    }

    private func updateDisplay() {
        let min = remaining / 60
        let sec = remaining % 60
        timeLabel.stringValue = String(format: "%02d:%02d", min, sec)
        progressBar.progress = Double(remaining) / Double(totalSeconds)
    }
}

app.run()
