// Thock — mechanical keyboard sounds for any Mac keyboard.
// Single-file AppKit menu bar app. All sounds are synthesized at runtime.

import Cocoa
import AVFoundation
import ServiceManagement

let SR: Double = 44100

// MARK: - Switch profiles
// Every sound is noise shaped by short, low-Q resonances (case, keycap, plate),
// which is what real switches sound like — impacts, not pitched notes.

struct Profile {
    var name: String
    var group: String
    var caseF: Double        // case / plate body resonance (Hz) — the "thock"
    var caseQ: Double
    var capF: Double         // keycap plastic resonance (Hz) — the "clack"
    var thock: Double
    var clack: Double
    var air: Double          // raw high-frequency crispness
    var tick: Double = 0     // click jacket / click bar before bottom-out
    var tickF: Double = 3800
    var release: Double = 0.4
    var rattle: Double = 0.2 // stabilizer rattle on big keys
    var spring: Double = 0   // buckling-spring ping (very short)
}

let profiles: [Profile] = [
    Profile(name: "Cream", group: "Linear", caseF: 380, caseQ: 2.2, capF: 1600, thock: 0.9, clack: 0.6, air: 0.15, release: 0.4, rattle: 0.15),
    Profile(name: "Deep Thock", group: "Linear", caseF: 250, caseQ: 2.8, capF: 1100, thock: 1.3, clack: 0.35, air: 0.08, release: 0.3, rattle: 0.3),
    Profile(name: "Marble Clack", group: "Linear", caseF: 520, caseQ: 1.6, capF: 2600, thock: 0.5, clack: 1.1, air: 0.35, release: 0.5, rattle: 0.2),
    Profile(name: "Silent Linear", group: "Linear", caseF: 300, caseQ: 1.2, capF: 900, thock: 0.5, clack: 0.12, air: 0.02, release: 0.1, rattle: 0.05),
    Profile(name: "Brown Bump", group: "Tactile", caseF: 420, caseQ: 1.8, capF: 1800, thock: 0.7, clack: 0.6, air: 0.15, tick: 0.12, tickF: 2600, release: 0.35),
    Profile(name: "Thocky Tactile", group: "Tactile", caseF: 300, caseQ: 2.5, capF: 1300, thock: 1.1, clack: 0.5, air: 0.1, tick: 0.15, tickF: 2400, release: 0.55, rattle: 0.25),
    Profile(name: "Blue Clicky", group: "Clicky", caseF: 480, caseQ: 1.8, capF: 2200, thock: 0.6, clack: 0.7, air: 0.25, tick: 1.0, tickF: 4200, release: 0.6),
    Profile(name: "Box Click", group: "Clicky", caseF: 400, caseQ: 2.0, capF: 1900, thock: 0.8, clack: 0.6, air: 0.2, tick: 0.8, tickF: 3000, release: 0.5),
    Profile(name: "Buckling Spring", group: "Vintage", caseF: 340, caseQ: 1.8, capF: 1500, thock: 1.0, clack: 0.8, air: 0.25, tick: 0.9, tickF: 3300, release: 0.45, rattle: 0.5, spring: 0.35),
    Profile(name: "Old Office", group: "Vintage", caseF: 450, caseQ: 1.0, capF: 1200, thock: 0.45, clack: 0.45, air: 0.1, release: 0.25, rattle: 0.4),
]

enum KeyKind: Int, CaseIterable { case normal = 0, big, space, mouse }

// MARK: - Synthesis

struct RNG {
    var s: UInt64
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double(s >> 11) / Double(UInt64(1) << 53)
    }
    mutating func bi() -> Double { next() * 2 - 1 }
}

/// RBJ band-pass (0 dB peak). Low Q keeps it a "knock", not a note.
struct BandPass {
    var b0 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
    init(_ f: Double, _ q: Double) {
        let w = 2 * .pi * min(f, SR * 0.45) / SR
        let alpha = sin(w) / (2 * q)
        let a0 = 1 + alpha
        b0 = alpha / a0; b2 = -alpha / a0
        a1 = -2 * cos(w) / a0; a2 = (1 - alpha) / a0
    }
    mutating func run(_ x: Double) -> Double {
        let y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

func finish(_ buf: inout [Double], target: Double) -> [Float] {
    let n = buf.count
    let fade = Int(SR * 0.01)
    for i in 0..<fade { buf[n - 1 - i] *= Double(i) / Double(fade) }
    let peak = buf.reduce(0) { max($0, abs($1)) }
    let g = peak > 0 ? target / peak : 0
    return buf.map { Float($0 * g) }
}

func renderKey(_ p: Profile, kind: KeyKind, press: Bool, tone: Double, seed: UInt64) -> [Float] {
    var r = RNG(s: seed &* 2654435761 &+ 977)
    _ = r.next()
    let n = Int(SR * 0.09)
    let fMul = pow(2.0, tone * 0.5)
    func jit(_ amt: Double) -> Double { 1 + r.bi() * amt }

    var caseF = p.caseF * fMul * jit(0.06), capF = p.capF * fMul * jit(0.08)
    var thock = p.thock * max(0.2, 1 - tone * 0.4), clack = p.clack * (1 + tone * 0.5)
    var air = p.air * max(0, 1 + tone), tick = p.tick, rattle = 0.0, spring = p.spring
    var caseQ = p.caseQ
    var target = 0.85

    switch kind {
    case .big: caseF *= 0.85; capF *= 0.9; thock *= 1.2; rattle = p.rattle; target = 0.9
    case .space: caseF *= 0.7; capF *= 0.8; thock *= 1.45; rattle = p.rattle * 1.5; caseQ *= 1.1; target = 0.95
    case .mouse:
        caseF = 900 * fMul; caseQ = 1.2; capF = 3200 * fMul; thock = 0.4; clack = 1.0; air = 0.4
        tick = 0; spring = 0; target = 0.6
    case .normal: break
    }
    if !press {
        // up-stroke: stem slaps the top housing — lighter and higher
        caseF *= 1.25; capF *= 1.2; thock *= 0.35; clack *= 0.8; air *= 0.7
        tick *= 0.5; spring *= 0.5; rattle *= 0.4
        target *= kind == .mouse ? 0.6 : min(1, max(0.05, p.release))
    }

    // 1) Excitation: a few sharp noise impulses (contact, bottom-out, bounce, rattle)
    var exc = [Double](repeating: 0, count: n)
    func burst(at t0: Double, amp: Double, decay: Double) {
        let s = Int(t0 * SR)
        let len = min(n - s, Int(decay * SR * 8))
        guard s >= 0, len > 0 else { return }
        for i in 0..<len { exc[s + i] += amp * r.bi() * exp(-Double(i) / SR / decay) }
    }
    let travel = kind == .mouse ? 0.0 : (tick > 0 && press ? 0.006 : 0.0025) * jit(0.25)
    if kind != .mouse { burst(at: 0, amp: 0.12, decay: 0.0006) }       // finger meets keycap
    burst(at: travel, amp: 1.0, decay: kind == .mouse ? 0.0003 : 0.0008)   // bottom-out
    burst(at: travel + 0.0022 * jit(0.3), amp: 0.25, decay: 0.0006)    // tiny bounce
    if rattle > 0 {
        burst(at: travel + 0.009 * jit(0.3), amp: rattle * 0.5, decay: 0.0007)
        burst(at: travel + 0.017 * jit(0.3), amp: rattle * 0.3, decay: 0.0007)
    }

    // 2) Shape it through the body / keycap resonances
    var low = BandPass(caseF, caseQ), mid = BandPass(capF, 1.4)
    var tickBP = BandPass(p.tickF * fMul, 3.5), springBP = BandPass(2700 * fMul, 9)
    var tickExc = [Double](repeating: 0, count: n)
    if tick > 0 {
        let len = Int(SR * 0.004)
        for i in 0..<min(len, n) { tickExc[i] = tick * r.bi() * exp(-Double(i) / SR / 0.0005) }
    }
    var out = [Double](repeating: 0, count: n)
    var smooth = 0.0
    let lpK = 0.35 + 0.6 * max(0, min(1, 0.5 + tone * 0.5))
    for i in 0..<n {
        let x = exc[i]
        var s = low.run(x) * thock * 3.0 + mid.run(x) * clack * 1.6 + x * air * 0.5
        if tick > 0 { s += tickBP.run(tickExc[i]) * 2.2 + tickExc[i] * 0.3 }
        if spring > 0 { s += springBP.run(x) * spring * 2.0 }
        smooth += lpK * (s - smooth)
        out[i] = smooth
    }
    return finish(&out, target: min(0.98, target * jit(0.1)))
}

enum Ambient: Int, CaseIterable {
    case off = 0, rain, ocean, fire, brown
    var title: String { ["Off", "Rain", "Ocean", "Fireplace", "Brown noise"][rawValue] }
}

func renderAmbient(_ a: Ambient) -> [Float] {
    let L = Int(SR * 16), X = Int(SR * 1)
    var r = RNG(s: 42 + UInt64(a.rawValue))
    var raw = [Double](repeating: 0, count: L + X)
    var brown = 0.0, lp1 = 0.0, lp2 = 0.0
    var events: [(start: Int, f: Double, amp: Double)] = []
    for i in 0..<(L + X) {
        let t = Double(i) / SR
        let w = r.bi()
        brown = (brown + 0.02 * w) / 1.02
        lp1 += 0.25 * (w - lp1)
        lp2 += 0.03 * (w - lp2)
        var s = 0.0
        switch a {
        case .brown: s = brown * 3.5
        case .ocean:
            let swell = 0.3 + 0.7 * pow(sin(.pi * t / 8), 2)
            s = (brown * 3 + (lp1 - lp2) * 0.4 * swell) * swell
        case .rain:
            s = (lp1 - lp2) * 0.55 + brown * 0.8
            if r.next() < 45 / SR { events.append((i, 1800 + r.next() * 3500, 0.15 + r.next() * 0.35)) }
        case .fire:
            s = brown * 2.2 + lp2 * 0.6
            if r.next() < 6 / SR { events.append((i, 0, 0.3 + r.next() * 0.9)) }
        case .off: break
        }
        events.removeAll { i - $0.start > Int(SR * 0.02) }
        for e in events {
            let te = Double(i - e.start) / SR
            s += e.f > 0 ? e.amp * sin(2 * .pi * e.f * te) * exp(-te / 0.004)
                         : e.amp * (w - lp1) * exp(-te / 0.0012)
        }
        raw[i] = s
    }
    // crossfade the tail into the head so the loop is seamless
    var out = Array(raw[0..<L])
    for i in 0..<X {
        let g = Double(i) / Double(X)
        out[i] = raw[i] * g + raw[L + i] * (1 - g)
    }
    let peak = out.reduce(0) { max($0, abs($1)) }
    return out.map { Float($0 / max(peak, 1e-9) * 0.6) }
}

// MARK: - Audio

final class Audio {
    let engine = AVAudioEngine()
    let format = AVAudioFormat(standardFormatWithSampleRate: SR, channels: 1)!
    var players: [AVAudioPlayerNode] = []
    let ambientPlayer = AVAudioPlayerNode()
    var ambientBuffer: AVAudioPCMBuffer?
    var idx = 0

    init() {
        for _ in 0..<24 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        engine.attach(ambientPlayer)
        engine.connect(ambientPlayer, to: engine.mainMixerNode, format: format)
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.restart()
        }
        start()
    }

    func start() {
        engine.prepare()
        try? engine.start()
        players.forEach { $0.play() }
        if let b = ambientBuffer {
            ambientPlayer.scheduleBuffer(b, at: nil, options: [.loops, .interrupts])
            ambientPlayer.play()
        }
    }

    func restart() { engine.stop(); start() }

    func buffer(_ samples: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        b.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            b.floatChannelData![0].update(from: src.baseAddress!, count: samples.count)
        }
        return b
    }

    func play(_ b: AVAudioPCMBuffer, pan: Float, volume: Float) {
        if !engine.isRunning { start() }
        let p = players[idx]
        idx = (idx + 1) % players.count
        p.pan = pan
        p.volume = volume
        p.scheduleBuffer(b, at: nil, options: .interrupts)
        if !p.isPlaying { p.play() }
    }

    func setAmbient(_ a: Ambient, volume: Float) {
        ambientPlayer.stop()
        ambientBuffer = nil
        guard a != .off else { return }
        let samples = renderAmbient(a)
        let b = buffer(samples)
        ambientBuffer = b
        ambientPlayer.volume = volume
        if !engine.isRunning { start() }
        ambientPlayer.scheduleBuffer(b, at: nil, options: [.loops, .interrupts])
        ambientPlayer.play()
    }
}

// MARK: - Keyboard geometry (for stereo placement)

let keyX: [Int64: Double] = {
    let rows: [[Int64]] = [
        [53, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111],
        [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51],
        [48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
        [57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 36],
        [56, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 60],
        [63, 59, 58, 55, 49, 54, 61, 123, 125, 124],
    ]
    var m: [Int64: Double] = [:]
    for row in rows {
        for (i, k) in row.enumerated() { m[k] = (Double(i) + 0.5) / Double(row.count) }
    }
    m[49] = 0.45; m[126] = 0.92; m[76] = 0.95
    return m
}()
let bigKeys: Set<Int64> = [36, 51, 48, 57, 56, 60, 76, 117]
let modifierKeys: Set<Int64> = [54, 55, 56, 58, 59, 60, 61, 62, 63]

// MARK: - Menu slider view

final class SliderView: NSView {
    let slider: NSSlider
    let onChange: (Double) -> Void

    init(title: String, value: Double, min: Double, max: Double, onChange: @escaping (Double) -> Void) {
        self.onChange = onChange
        slider = NSSlider(value: value, minValue: min, maxValue: max, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 250, height: 46))
        let label = NSTextField(labelWithString: title)
        label.font = .menuFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.frame = NSRect(x: 20, y: 26, width: 220, height: 16)
        slider.frame = NSRect(x: 18, y: 4, width: 216, height: 20)
        slider.target = self
        slider.action = #selector(changed)
        addSubview(label)
        addSubview(slider)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func changed() { onChange(slider.doubleValue) }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let d = UserDefaults.standard
    let audio = Audio()
    var statusItem: NSStatusItem!
    var tap: CFMachPort?
    var permissionTimer: Timer?
    var bank: [[AVAudioPCMBuffer]] = []   // [kind*2 + (press ? 0 : 1)] -> variations
    var heldMods = Set<Int64>()
    var recentKeys: [Date] = []

    var enabled: Bool { get { d.bool(forKey: "enabled") } set { d.set(newValue, forKey: "enabled"); updateIcon() } }
    var profileIndex: Int { get { min(d.integer(forKey: "profile"), profiles.count - 1) } set { d.set(newValue, forKey: "profile") } }
    var volume: Double { get { d.double(forKey: "volume") } set { d.set(newValue, forKey: "volume") } }
    var tone: Double { get { d.double(forKey: "tone") } set { d.set(newValue, forKey: "tone") } }
    var mouseOn: Bool { get { d.bool(forKey: "mouse") } set { d.set(newValue, forKey: "mouse") } }
    var spatial: Bool { get { d.bool(forKey: "spatial") } set { d.set(newValue, forKey: "spatial") } }
    var releaseOn: Bool { get { d.bool(forKey: "release") } set { d.set(newValue, forKey: "release") } }
    var ambient: Ambient { get { Ambient(rawValue: d.integer(forKey: "ambient")) ?? .off } set { d.set(newValue.rawValue, forKey: "ambient") } }
    var ambientVolume: Double { get { d.double(forKey: "ambientVolume") } set { d.set(newValue, forKey: "ambientVolume") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        d.register(defaults: ["enabled": true, "profile": 0, "volume": 0.6, "tone": 0.0, "mouse": true,
                              "spatial": true, "release": true, "ambient": 0, "ambientVolume": 0.3])
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()
        renderBank()
        if ambient != .off { audio.setAmbient(ambient, volume: Float(ambientVolume)) }
        diag("launched v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?") · audio running=\(audio.engine.isRunning) · output rate=\(audio.engine.outputNode.outputFormat(forBus: 0).sampleRate) · enabled=\(enabled) volume=\(volume)")
        startTapOrWait()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let s = "status: inputMonitoring=\(CGPreflightListenEventAccess()) accessibility=\(AXIsProcessTrusted()) monitor=\(self.globalMonitor != nil) tap=\(self.tap != nil) heardKeys=\(self.keysSeen > 0) heardMouse=\(self.mouseSeen > 0) audioRunning=\(self.audio.engine.isRunning) enabled=\(self.enabled)"
            if s != self.lastStatus { self.diag(s); self.lastStatus = s }
        }
    }

    // MARK: Diagnostics (~/Library/Logs/Thock.log — counts only, never key contents)

    var keysSeen = 0, mouseSeen = 0, soundsPlayed = 0
    var lastStatus = ""
    func diag(_ msg: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Thock.log")
        let line = "\(Date()) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }

    // MARK: Sounds

    func renderBank() {
        let p = profiles[profileIndex]
        var b: [[AVAudioPCMBuffer]] = []
        for kind in KeyKind.allCases {
            for press in [true, false] {
                b.append((0..<8).map { v in
                    audio.buffer(renderKey(p, kind: kind, press: press, tone: tone,
                                           seed: UInt64(kind.rawValue * 100 + (press ? 0 : 50) + v + 1)))
                })
            }
        }
        bank = b
    }

    func play(_ kind: KeyKind, press: Bool, x: Double) {
        guard enabled, !bank.isEmpty else { return }
        if !press && !releaseOn && kind != .mouse { return }
        let set = bank[kind.rawValue * 2 + (press ? 0 : 1)]
        let pan = spatial ? Float((x * 2 - 1) * 0.75) : 0
        audio.play(set.randomElement()!, pan: pan, volume: Float(volume))
        soundsPlayed += 1
    }

    func preview() {
        play(.normal, press: true, x: 0.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { self.play(.normal, press: false, x: 0.4) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.play(.normal, press: true, x: 0.6) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.27) { self.play(.normal, press: false, x: 0.6) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.play(.space, press: true, x: 0.45) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.play(.space, press: false, x: 0.45) }
    }

    // MARK: Event tap

    var globalMonitor: Any?
    var hasKeyboard: Bool { CGPreflightListenEventAccess() || AXIsProcessTrusted() }

    func startTapOrWait() {
        let im = CGPreflightListenEventAccess(), ax = AXIsProcessTrusted()
        diag("startup: inputMonitoring=\(im) accessibility=\(ax)")
        if im {
            diag("using event tap · created=\(startTap())")
        } else {
            // Key presses need Input Monitoring on current macOS — always ask for it.
            diag("requesting input monitoring · prompt shown=\(!CGRequestListenEventAccess())")
            if ax { startGlobalMonitor() }
        }
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            if CGPreflightListenEventAccess() && self.tap == nil {
                self.stopGlobalMonitor()
                self.diag("input monitoring granted · tap created=\(self.startTap())")
                self.updateIcon()
            } else if self.tap == nil && self.globalMonitor == nil && AXIsProcessTrusted() {
                self.startGlobalMonitor()
                self.updateIcon()
            }
        }
    }

    /// Fallback that uses the Accessibility permission instead of Input Monitoring.
    func startGlobalMonitor() {
        guard globalMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp,
                                           .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] e in
            guard let self, let cg = e.cgEvent, let t = CGEventType(rawValue: UInt32(e.type.rawValue)) else { return }
            self.handle(t, cg)
        }
        diag("using accessibility monitor · created=\(globalMonitor != nil)")
    }

    func stopGlobalMonitor() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
    }

    func startTap() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp,
                                    .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            let me = Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue()
            me.handle(type, event)
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func handle(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let code = e.getIntegerValueField(.keyboardEventKeycode)
        let x = keyX[code] ?? 0.5
        let kind: KeyKind = code == 49 ? .space : (bigKeys.contains(code) ? .big : .normal)

        switch type {
        case .keyDown:
            keysSeen += 1
            // ⌃⌥⌘K toggles sound from anywhere
            let f = e.flags
            if code == 40 && f.contains(.maskControl) && f.contains(.maskAlternate) && f.contains(.maskCommand) {
                enabled.toggle()
                return
            }
            if e.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
            countKey()
            play(kind, press: true, x: x)
        case .keyUp:
            play(kind, press: false, x: x)
        case .flagsChanged:
            if code == 57 { play(.big, press: true, x: x); return }   // caps lock
            guard modifierKeys.contains(code) else { return }
            if heldMods.contains(code) { heldMods.remove(code); play(kind, press: false, x: x) }
            else { heldMods.insert(code); play(kind, press: true, x: x) }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            mouseSeen += 1
            if mouseOn { play(.mouse, press: true, x: mouseX()) }
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            if mouseOn { play(.mouse, press: false, x: mouseX()) }
        default: break
        }
    }

    func mouseX() -> Double {
        let loc = NSEvent.mouseLocation
        let frame = NSScreen.screens.first { $0.frame.contains(loc) }?.frame ?? NSScreen.main?.frame ?? .zero
        return frame.width > 0 ? Double((loc.x - frame.minX) / frame.width) : 0.5
    }

    // MARK: Stats (counts only — never which keys)

    var todayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return "count-" + f.string(from: Date())
    }

    func countKey() {
        d.set(d.integer(forKey: todayKey) + 1, forKey: todayKey)
        let now = Date()
        recentKeys.append(now)
        recentKeys.removeAll { now.timeIntervalSince($0) > 60 }
    }

    var wpm: Int {
        let now = Date()
        let recent = recentKeys.filter { now.timeIntervalSince($0) <= 60 }
        guard let first = recent.first, recent.count > 4 else { return 0 }
        let span = max(10, now.timeIntervalSince(first))
        return Int(Double(recent.count) / 5 / (span / 60))
    }

    // MARK: Menu

    func updateIcon() {
        guard let button = statusItem?.button else { return }
        let name = enabled ? "keyboard" : "keyboard.badge.ellipsis"
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: "Thock")
        button.appearsDisabled = !enabled || !hasKeyboard
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !CGPreflightListenEventAccess() {
            menu.addItem(item("⚠︎ Allow Input Monitoring (needed for keys)…", #selector(openPrivacy)))
            let hint = NSMenuItem(title: "Turn on Thock there, then restart it", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
            menu.addItem(item("Restart Thock", #selector(relaunch)))
            menu.addItem(.separator())
        }

        menu.addItem(item("Play Test Sound", #selector(testSound)))
        let toggle = item(enabled ? "Sound On" : "Sound Off", #selector(toggleEnabled))
        toggle.state = enabled ? .on : .off
        toggle.keyEquivalent = "k"
        toggle.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(toggle)

        let stats = NSMenuItem(title: "Today: \(d.integer(forKey: todayKey).formatted()) keys · \(wpm) wpm", action: nil, keyEquivalent: "")
        stats.isEnabled = false
        menu.addItem(stats)
        menu.addItem(.separator())

        // Switches
        let switchItem = NSMenuItem(title: "Switch: \(profiles[profileIndex].name)", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        var lastGroup = ""
        for (i, p) in profiles.enumerated() {
            if p.group != lastGroup {
                if !lastGroup.isEmpty { sub.addItem(.separator()) }
                let h = NSMenuItem(title: p.group, action: nil, keyEquivalent: "")
                h.isEnabled = false
                sub.addItem(h)
                lastGroup = p.group
            }
            let it = item(p.name, #selector(pickProfile(_:)))
            it.tag = i
            it.state = i == profileIndex ? .on : .off
            it.indentationLevel = 1
            sub.addItem(it)
        }
        switchItem.submenu = sub
        menu.addItem(switchItem)

        menu.addItem(sliderItem("Volume", volume, 0, 1) { [weak self] v in self?.volume = v })
        menu.addItem(sliderItem("Tone   ·   warm thock  ←→  bright clack", tone, -1, 1) { [weak self] v in
            guard let self else { return }
            self.tone = v
            self.renderBank()
        })

        menu.addItem(.separator())
        menu.addItem(check("Key release sounds", releaseOn, #selector(toggleRelease)))
        menu.addItem(check("Mouse clicks", mouseOn, #selector(toggleMouse)))
        menu.addItem(check("Spatial (left keys play left)", spatial, #selector(toggleSpatial)))

        // Ambient
        let ambItem = NSMenuItem(title: "Ambience: \(ambient.title)", action: nil, keyEquivalent: "")
        let amb = NSMenu()
        for a in Ambient.allCases {
            let it = item(a.title, #selector(pickAmbient(_:)))
            it.tag = a.rawValue
            it.state = a == ambient ? .on : .off
            amb.addItem(it)
        }
        amb.addItem(.separator())
        amb.addItem(sliderItem("Ambience volume", ambientVolume, 0, 1) { [weak self] v in
            self?.ambientVolume = v
            self?.audio.ambientPlayer.volume = Float(v)
        })
        ambItem.submenu = amb
        menu.addItem(ambItem)

        menu.addItem(.separator())
        if #available(macOS 13.0, *) {
            menu.addItem(check("Open at Login", SMAppService.mainApp.status == .enabled, #selector(toggleLogin)))
        }
        menu.addItem(item("Quit Thock", #selector(quit)))
        menu.items.last?.keyEquivalent = "q"
    }

    func item(_ title: String, _ sel: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        it.target = self
        return it
    }

    func check(_ title: String, _ on: Bool, _ sel: Selector) -> NSMenuItem {
        let it = item(title, sel)
        it.state = on ? .on : .off
        return it
    }

    func sliderItem(_ title: String, _ v: Double, _ lo: Double, _ hi: Double, _ cb: @escaping (Double) -> Void) -> NSMenuItem {
        let it = NSMenuItem()
        it.view = SliderView(title: title, value: v, min: lo, max: hi, onChange: cb)
        return it
    }

    @objc func toggleEnabled() { enabled.toggle() }
    @objc func testSound() {
        diag("test sound pressed · audioRunning=\(audio.engine.isRunning) enabled=\(enabled) volume=\(volume)")
        if !enabled { enabled = true }
        if volume < 0.05 { volume = 0.6 }
        preview()
    }
    @objc func toggleRelease() { releaseOn.toggle() }
    @objc func toggleMouse() { mouseOn.toggle() }
    @objc func toggleSpatial() { spatial.toggle() }

    @objc func pickProfile(_ s: NSMenuItem) {
        profileIndex = s.tag
        renderBank()
        preview()
    }

    @objc func pickAmbient(_ s: NSMenuItem) {
        ambient = Ambient(rawValue: s.tag) ?? .off
        audio.setAmbient(ambient, volume: Float(ambientVolume))
    }

    @objc func toggleLogin() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn't change Open at Login"
            a.informativeText = error.localizedDescription + "\n\nYou can add Thock in System Settings → General → Login Items."
            a.runModal()
        }
    }

    @objc func openAccessibility() {
        let opt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([opt: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc func openPrivacy() {
        CGRequestListenEventAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    @objc func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
