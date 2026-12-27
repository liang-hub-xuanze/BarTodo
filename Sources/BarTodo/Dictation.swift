import AVFoundation
import Foundation
import Speech

/// Press, speak, press again. Uses the system recogniser, told your course codes and labels beforehand.
@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var text = ""
    @Published private(set) var problem: String?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var isFinal = false

    func start(hints: [String]) async {
        guard !listening else { return }
        text = ""
        problem = nil
        isFinal = false
        guard await AVCaptureDevice.requestAccess(for: .audio), await Self.askForSpeech() else {
            problem = "请在系统设置里允许使用麦克风和语音识别"
            return
        }
        let language = Locale.preferredLanguages.first ?? "zh-CN"
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)) ?? SFSpeechRecognizer(),
              recognizer.isAvailable else {
            problem = "现在用不了语音识别"
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.contextualStrings = Array(hints.prefix(100))
        guard engine.inputNode.outputFormat(forBus: 0).sampleRate > 0 else {
            problem = "没有找到麦克风"
            return
        }
        Self.connect(engine.inputNode, to: request)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            problem = "麦克风没有启动"
            return
        }
        self.request = request
        listening = true
        task = Self.recognise(request, with: recognizer) { [weak self] heard, isFinal in
            Task { @MainActor [weak self] in
                guard let self, self.task != nil else { return }
                if let heard, !heard.isEmpty { self.text = heard }
                if isFinal { self.isFinal = true }
            }
        }
    }

    /// Stops, gives the recogniser a moment to settle the last words, and returns what was heard.
    func stop() async -> String {
        guard listening else { return "" }
        listening = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        for _ in 0..<15 where !isFinal { try? await Task.sleep(for: .milliseconds(100)) }
        task?.cancel()
        task = nil
        request = nil
        return text
    }

    // These callbacks arrive on background threads, so they are made outside the main actor.

    private nonisolated static func askForSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    private nonisolated static func connect(_ node: AVAudioInputNode, to request: SFSpeechAudioBufferRecognitionRequest) {
        node.installTap(onBus: 0, bufferSize: 1024, format: node.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func recognise(
        _ request: SFSpeechAudioBufferRecognitionRequest, with recognizer: SFSpeechRecognizer,
        heard: @escaping @Sendable (String?, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            heard(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }
}
