import Foundation
@preconcurrency import AVFoundation

enum Voice: Int, CaseIterable, Identifiable {
    case heart = 3, bella = 2, michael = 16, echo = 12, mac = -1
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .heart: return "Kokoro · Heart"
        case .bella: return "Kokoro · Bella"
        case .michael: return "Kokoro · Michael"
        case .echo: return "Kokoro · Echo"
        case .mac: return "Mac · Samantha"
        }
    }
}

private extension Data {
    mutating func put<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}

private enum VoiceError: Error { case failed }

// A worker crash, timeout or missing model cannot take the menu bar app down.
actor NeuralVoice {
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private let bundle: URL
    init(bundle: URL = Bundle.main.bundleURL) { self.bundle = bundle }

    private func start() throws {
        let task = Process(), request = Pipe(), response = Pipe()
        task.executableURL = bundle.appendingPathComponent("Contents/Helpers/VoiceWorker")
        task.currentDirectoryURL = bundle.appendingPathComponent("Contents/Resources/Kokoro")
        task.standardInput = request
        task.standardOutput = response
        task.standardError = FileHandle.nullDevice
        try task.run()
        process = task
        input = request.fileHandleForWriting
        output = response.fileHandleForReading
    }

    private func read(_ count: Int) throws -> Data {
        var bytes = Data()
        while bytes.count < count {
            guard let block = try output?.read(upToCount: count - bytes.count),
                  !block.isEmpty else { throw VoiceError.failed }
            bytes.append(block)
        }
        return bytes
    }

    // Load the model before the first reply so it starts speaking sooner.
    func warm() {
        if process?.isRunning != true { try? start() }
    }

    // Returns empty Data when Kokoro has nothing to say for this text, nil on failure.
    func wave(_ text: String, voice: Voice) -> Data? {
        guard (1...8192).contains(text.utf8.count), voice != .mac else { return nil }
        do {
            if process?.isRunning != true { try start() }
            guard let process, let input else { return nil }
            let timeout = DispatchWorkItem { [weak process] in
                if let process, process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 25, execute: timeout)
            defer { timeout.cancel() }
            var payload = Data()
            payload.put(UInt32(voice.rawValue))
            payload.put(UInt32(text.utf8.count))
            payload.append(contentsOf: text.utf8)
            try input.write(contentsOf: payload)
            let count = try read(4).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
            // The worker answers 0 when a piece produces no audio. Skip it and keep the worker.
            if count == 0 { return Data() }
            guard (45...6_000_000).contains(count) else { throw VoiceError.failed }
            let data = try read(count)
            guard data.starts(with: "RIFF".utf8) else { throw VoiceError.failed }
            return data
        } catch {
            if let process, process.isRunning { process.terminate() }
            process = nil
            input = nil
            output = nil
            return nil
        }
    }
}

// Use Apple's installed system voice in render-only mode. Both engines feed the
// same player, so pause, speed, cancellation and silent tests work identically.
@MainActor
final class MacVoice {
    private var synth: AVSpeechSynthesizer?
    private var buffers = Data()
    private var rate: UInt32 = 0
    private var continuation: CheckedContinuation<Data?, Never>?

    func wave(_ text: String) async -> Data? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let speech = AVSpeechSynthesizer()
            self.synth = speech
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = AVSpeechSynthesisVoice.speechVoices().first {
                $0.identifier.hasPrefix("com.apple.") && $0.name.hasPrefix("Samantha") && $0.language == "en-US"
            } ?? AVSpeechSynthesisVoice(language: "en-US")
            speech.write(utterance) { [weak self] buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    DispatchQueue.main.async { self?.finish() }
                    return
                }
                let frames = Int(pcm.frameLength)
                let sampleRate = UInt32(pcm.format.sampleRate)
                var bytes = Data()
                if let a = pcm.floatChannelData?[0] {
                    for i in 0..<frames {
                        let sample = a[i * pcm.stride]
                        bytes.put(Int16(max(-1, min(1, sample)) * 32767))
                    }
                } else if let a = pcm.int16ChannelData?[0] {
                    for i in 0..<frames { bytes.put(a[i * pcm.stride]) }
                }
                let samples = bytes
                DispatchQueue.main.async {
                    self?.buffers.append(samples)
                    self?.rate = sampleRate
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { [weak self] in self?.finish(failed: true) }
        }
    }

    private func finish(failed: Bool = false) {
        guard let pending = continuation else { return }
        continuation = nil
        synth = nil
        guard !failed, rate > 0, !buffers.isEmpty else { pending.resume(returning: nil); return }
        var file = Data("RIFF".utf8)
        file.put(UInt32(36 + buffers.count))
        file.append(contentsOf: "WAVEfmt ".utf8)
        file.put(UInt32(16))
        file.put(UInt16(1)); file.put(UInt16(1))
        file.put(rate); file.put(rate * 2)
        file.put(UInt16(2)); file.put(UInt16(16))
        file.append(contentsOf: "data".utf8)
        file.put(UInt32(buffers.count))
        file.append(buffers)
        pending.resume(returning: file)
    }
}

protocol Playback: AnyObject {
    var delegate: AVAudioPlayerDelegate? { get set }
    var enableRate: Bool { get set }
    var rate: Float { get set }
    func play() -> Bool
    func pause()
    func stop()
}
extension AVAudioPlayer: Playback {}

@MainActor
final class Speech: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let sample = "Welcome to Skydive Reader. The morning sky is clear."
    @Published var voice = Voice.heart {
        didSet { if testing && voice != oldValue { stop() } }
    }
    @Published private(set) var testing = false
    @Published var speed: Double = 1 { didSet { player?.rate = Float(speed) } }
    @Published private(set) var last = ""
    @Published private(set) var paused = false
    @Published private(set) var busy = false
    @Published private(set) var speaking = false
    @Published private(set) var notice = ""
    private var recent = RecentReplies()
    private let engine: NeuralVoice
    private let makePlayer: (Data) throws -> Playback
    init(engine: NeuralVoice = NeuralVoice(), makePlayer: @escaping (Data) throws -> Playback = { try AVAudioPlayer(data:$0) }) {
        self.engine = engine
        self.makePlayer = makePlayer
        super.init()
    }
    private var pieces: [String] = []
    private var player: Playback?
    private var prepared: Data?
    private var rendering = false
    private var generation = 0
    private var useBackup = false

    func warm() {
        guard voice != .mac, !useBackup else { return }
        let engine = engine
        Task { await engine.warm() }
    }

    func submit(_ raw: String, direct: Bool = false) {
        let clean = Prose.clean(raw)
        guard !clean.isEmpty, recent.accept(clean) else { return }
        if direct || testing { stop() }
        last = clean
        pieces.append(contentsOf: Prose.chunks(clean))
        drive()
    }

    // Play a fixed, repeatable sample without affecting Last reply, duplicate
    // filtering or an in-progress conversation. A new reply takes priority.
    func testVoice() {
        guard !busy else { return }
        notice = ""
        if voice != .mac { useBackup = false }
        testing = true
        pieces = [Self.sample]
        drive()
    }

    func repeatLast() {
        guard !last.isEmpty else { return }
        stop()
        pieces = Prose.chunks(last)
        drive()
    }

    func stop(clear: Bool = false) {
        generation += 1
        player?.stop()
        player = nil
        prepared = nil
        rendering = false
        pieces.removeAll()
        paused = false
        busy = false
        speaking = false
        testing = false
        notice = ""
        if clear { last = ""; recent = RecentReplies() }
    }

    func togglePause() {
        guard busy else { return }
        paused.toggle()
        if paused { player?.pause() }
        else if let player { if !player.play() { fail() } }
        else { drive() }
    }

    private func fail() {
        stop()
        notice = "Audio unavailable. Try the Mac voice or check your output."
    }

    private func drive() {
        guard !paused else { return }
        if player == nil, let data = prepared {
            prepared = nil
            guard let audio = try? makePlayer(data) else { fail(); return }
            audio.delegate = self
            audio.enableRate = true
            audio.rate = Float(speed)
            player = audio
            guard audio.play() else { fail(); return }
            speaking = true
        }
        busy = player != nil || rendering || !pieces.isEmpty
        if !busy { testing = false }
        // Render at most one buffer ahead. Discard every stale result after Stop.
        guard prepared == nil, !rendering, !pieces.isEmpty else { return }
        rendering = true
        let piece = pieces.removeFirst(), token = generation, selected = voice
        Task {
            var data: Data?
            if selected != .mac && !useBackup {
                let started = Date()
                data = await engine.wave(piece, voice: selected)
                // A quick worker failure restarts it once instead of switching voices for the session.
                // A timeout falls back right away so the reply is not delayed twice.
                if data == nil, token == generation, Date().timeIntervalSince(started) < 5 {
                    data = await engine.wave(piece, voice: selected)
                }
            }
            guard token == generation else { return }
            if data?.isEmpty == true && testing { data = nil }
            if data?.isEmpty == true {
                rendering = false
                drive()
                return
            }
            if data == nil {
                if selected != .mac {
                    useBackup = true
                    notice = "Using the Mac voice. Click Test voice to retry Kokoro."
                }
                data = await MacVoice().wave(piece)
            }
            guard token == generation else { return }
            rendering = false
            guard let data else { fail(); return }
            prepared = data
            drive()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ audio: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in self?.finished(audio, success:flag) }
    }

    func finished(_ audio: Playback, success: Bool) {
        guard player === audio else { return }
        player = nil
        speaking = false
        if success { drive() } else { fail() }
    }
}
