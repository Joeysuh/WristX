import AVFoundation
import Combine
import Foundation

/// Hands-free Read Aloud engine (AirPods / Watch speaker / iPhone speaker).
@MainActor
final class SpeechManager: NSObject, ObservableObject {
    static let shared = SpeechManager()

    @Published private(set) var speakingPostID: String?
    private let synthesizer = AVSpeechSynthesizer()
    private var activeUtteranceID: ObjectIdentifier?

    override private init() {
        super.init()
        synthesizer.delegate = self
    }

    func isSpeaking(postID: String) -> Bool {
        speakingPostID == postID && synthesizer.isSpeaking
    }

    func toggleSpeak(postID: String, text: String) {
        if isSpeaking(postID: postID) {
            stop()
            return
        }
        stop()
        let cleaned = text.trimmed
        guard !cleaned.isEmpty else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.duckOthers])
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        activeUtteranceID = ObjectIdentifier(utterance)
        speakingPostID = postID
        synthesizer.speak(utterance)
    }

    func stop() {
        activeUtteranceID = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speakingPostID = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func clearIfCurrent(_ utteranceID: ObjectIdentifier) {
        guard activeUtteranceID == utteranceID else { return }
        activeUtteranceID = nil
        speakingPostID = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension SpeechManager: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.clearIfCurrent(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.clearIfCurrent(id) }
    }
}
