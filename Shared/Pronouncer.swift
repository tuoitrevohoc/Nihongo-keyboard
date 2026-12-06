import AVFoundation

/// Reads Japanese aloud with the built-in ja-JP voice, offline: what is typed
/// stays on the iPhone.
///
/// A keyboard without Full Access may not be allowed to activate an audio
/// session (AVAudioSession throws), and then the synthesizer stays silent.
/// The caller learns that through `done(false)`: either the session refused,
/// or speech did not start within a moment.
final class Pronouncer: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Pronouncer()

    private let synthesizer = AVSpeechSynthesizer()
    private var pending: ((Bool) -> Void)?
    private var watchdog: DispatchWorkItem?

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// The voice is part of iOS, so no download is needed.
    static var voice: AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice(language: "ja-JP")
            ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix("ja") }
    }

    /// Reads `text`; `slow` reads it at a learner's pace.
    func speak(_ text: String, slow: Bool = false, done: @escaping (Bool) -> Void) {
        report(true) // a replaced request is not a failure
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        guard let voice = Self.voice else { done(false); return }
        // Without the app's session, let the system play it out of process instead;
        // the watchdog below tells us if that is not allowed either.
        synthesizer.usesApplicationAudioSession = activate()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (slow ? 0.6 : 0.85)
        pending = done
        let watchdog = DispatchWorkItem { [weak self] in self?.report(false) }
        self.watchdog = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: watchdog)
        synthesizer.speak(utterance)
    }

    /// Activates the app's audio session; false when it is not allowed (a keyboard without Full Access).
    private func activate() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            return true
        } catch {
            return false
        }
    }

    private func report(_ ok: Bool) {
        watchdog?.cancel()
        watchdog = nil
        let callback = pending
        pending = nil
        callback?(ok)
    }

    private func release() {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        DispatchQueue.main.async { self.report(true) }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async { if self.synthesizer.usesApplicationAudioSession { self.release() } }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        DispatchQueue.main.async { if self.synthesizer.usesApplicationAudioSession { self.release() } }
    }
}
