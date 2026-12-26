import AVFoundation
import KolomCore
import SwiftUI

// SpeechAnalyzer came with the same SDK as FoundationModels; Speech alone is older.
#if canImport(FoundationModels)
    import Speech
#endif

/// The microphone of the Ask Kolom bar. Apple's on-device transcriber (macOS 26)
/// turns speech into text while the bar is open; audio is never written or sent.
/// Everything here runs on the main thread except the capture callback.
final class VoiceInput: ObservableObject {
    enum State: Equatable { case off, preparing, listening }
    @Published private(set) var state = State.off
    /// One line for the bar: what the microphone is doing, or why it is not.
    @Published private(set) var note: String?
    /// What was heard so far.
    private(set) var words = ""
    var heard: (String) -> Void = { _ in }
    /// The person stopped talking.
    var finished: () -> Void = {}
    /// macOS asked about the microphone, which took the keyboard from the bar.
    var answered: () -> Void = {}
    var active: Bool { state != .off }

    /// Listening when the bar opens; the microphone button changes it.
    static var wanted: Bool {
        get { UserDefaults.standard.object(forKey: "askVoice") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "askVoice") }
    }

    private var turn = VoiceTurn(started: Date())
    private var timer: Timer?
    private var work: Task<Void, Never>?
    private var capture: MicrophoneCapture?

    func start() {
        guard state == .off, !SmokeMode.active else { return }
        #if canImport(FoundationModels)
            // Asking for the microphone without a usage text ends the process.
            guard #available(macOS 26, *), Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil
            else { return }
            words = ""
            note = nil
            state = .preparing
            work = Task { @MainActor [weak self] in
                do {
                    try await self?.listen()
                } catch is CancellationError {
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.stop(note: (error as? Problem)?.text ?? "Could not listen: \(error.localizedDescription)")
                }
            }
        #endif
    }

    func stop() { stop(note: nil) }

    private func stop(note: String?) {
        self.note = note
        timer?.invalidate()
        timer = nil
        capture?.stop()
        capture = nil
        // Cancelling also ends the transcriber; see listen().
        work?.cancel()
        work = nil
        if state != .off { state = .off }
    }

    private struct Problem: Error { let text: String }

    private func tick() {
        switch turn.check(at: Date()) {
        case .wait: break
        case .giveUp: stop(note: "Heard nothing, so the microphone is off. Click it to try again.")
        case .submit:
            stop()
            finished()
        }
    }

    #if canImport(FoundationModels)
        @available(macOS 26, *)
        @MainActor private func listen() async throws {
            guard AVCaptureDevice.default(for: .audio) != nil else {
                throw Problem(text: "No microphone is connected to this Mac. You can type instead.")
            }
            guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
            else { throw Problem(text: "Apple's on-device speech does not support this Mac or its language. You can type instead.") }
            let first = AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            try Task.checkCancellation()
            if first { answered() }
            guard allowed else {
                throw Problem(text: "Kolom may not use the microphone. Allow it in System Settings → Privacy & Security → Microphone.")
            }
            let transcriber = SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            // Usually there already. If not, macOS downloads it from Apple once.
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                note = "Getting Apple's speech model ready. You can type meanwhile."
                try await request.downloadAndInstall()
                try Task.checkCancellation()
                note = nil
            }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw Problem(text: "Apple's speech model is not ready yet. You can type instead.")
            }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
            let capture = try MicrophoneCapture(format: format) { feed.yield(AnalyzerInput(buffer: $0)) }
            try await withTaskCancellationHandler {
                try await analyzer.start(inputSequence: input)
                try Task.checkCancellation()
                self.capture = capture
                capture.start()
                turn = VoiceTurn(started: Date())
                state = .listening
                watchForSilence()
                var settled = ""
                for try await result in transcriber.results {
                    try Task.checkCancellation()
                    let part = String(result.text.characters)
                    if result.isFinal { settled += part }
                    hear(result.isFinal ? settled : settled + part)
                }
            } onCancel: {
                feed.finish()
                Task { await analyzer.cancelAndFinishNow() }
            }
        }
    #endif

    private func watchForSilence() {
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func hear(_ text: String) {
        turn.heard(text, at: Date())
        words = turn.words
        heard(words)
    }
}

/// Sends the default microphone's sound on in one format. AVCaptureSession, not
/// AVAudioEngine: the engine raises exceptions Swift cannot catch when a headset
/// changes its sample rate, and Kolom must not go down with windows out of view.
private final class MicrophoneCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "kolom.voice")
    private let format: AVAudioFormat
    private let deliver: (AVAudioPCMBuffer) -> Void

    struct Unusable: LocalizedError {
        var errorDescription: String? { "the microphone could not be opened." }
    }

    init(format: AVAudioFormat, deliver: @escaping (AVAudioPCMBuffer) -> Void) throws {
        self.format = format
        self.deliver = deliver
        super.init()
        guard let device = AVCaptureDevice.default(for: .audio) else { throw Unusable() }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        let layout = format.streamDescription.pointee
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: layout.mSampleRate,
            AVNumberOfChannelsKey: Int(layout.mChannelsPerFrame), AVLinearPCMBitDepthKey: Int(layout.mBitsPerChannel),
            AVLinearPCMIsFloatKey: layout.mFormatFlags & kAudioFormatFlagIsFloat != 0,
            AVLinearPCMIsNonInterleaved: !format.isInterleaved, AVLinearPCMIsBigEndianKey: false,
        ]
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Unusable() }
        session.addInput(input)
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
    }
    func start() { queue.async { [session] in session.startRunning() } }
    func stop() { queue.async { [session] in session.stopRunning() } }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        guard
            CMSampleBufferCopyPCMDataIntoAudioBufferList(
                sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList) == noErr
        else { return }
        deliver(buffer)
    }
}
