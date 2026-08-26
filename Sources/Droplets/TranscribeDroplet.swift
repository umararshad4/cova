import AppKit
import AVFoundation
import Speech

/// Dictation into the clipboard, on device.
///
/// `requiresOnDeviceRecognition` is set, and not as a nicety: without it `SFSpeechRecognizer` ships
/// audio to Apple's servers, which would make this the third thing in the app that leaves the Mac —
/// and the one carrying the user's voice. If on-device recognition is unavailable for the locale,
/// this reports that rather than quietly falling back to the network.
@MainActor
final class TranscribeDroplet: NSObject, Droplet, ObservableObject {
    let id = "transcribe"
    let title = L("Dictation")
    let symbol = "waveform.badge.mic"
    let summary = L("Speak, and the text lands on your clipboard. Recognised entirely on this Mac.")

    let enabled = Pref(key: "transcribe.enabled", path: \Settings.transcribeEnabled)
    let requiredPermissions: [Permission] = [.speech, .audioCapture]

    var state = DropletState()

    enum Phase: Equatable {
        case idle
        case listening
        case denied
        /// The locale has no on-device model, and we will not fall back to the network.
        case unavailableOffline
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var transcript = ""

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let engine = AVAudioEngine()

    func attach(to context: DropletContext) { state.context = context }

    func start() {
        recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer()
    }

    func stop() {
        finish()
        recognizer = nil
    }

    func toggle() {
        phase == .listening ? finish() : begin()
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            phase = .failed("Speech recognition is unavailable")
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            phase = .unavailableOffline
            return
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard status == .authorized else {
                    self.phase = .denied
                    return
                }
                self.listen()
            }
        }
    }

    private func listen() {
        guard let recognizer else { return }
        transcript = ""

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // A zero sample rate means the microphone is not actually available — installing a tap on
        // that format throws, which in an audio callback means a crash rather than an error.
        guard format.sampleRate > 0 else {
            phase = .failed("No microphone input")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            request.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            phase = .failed(error.localizedDescription)
            return
        }

        phase = .listening
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    self.transcript = result.bestTranscription.formattedString
                }
                if error != nil || result?.isFinal == true {
                    self.finish()
                }
            }
        }
    }

    /// Copies rather than types. Same trade as the clipboard and the emoji picker: typing needs
    /// Accessibility, and the island never took focus, so ⌘V lands where you were.
    private func finish() {
        guard phase == .listening || engine.isRunning else {
            phase = .idle
            return
        }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        phase = .idle

        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ClipboardStore.shared.expect(changeCount: NSPasteboard.general.changeCount)
        ctx.sound.play(.downloadComplete)
    }
}
