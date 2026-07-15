import AVFoundation

/// Text-to-speech for spoken alerts (e.g. "CamelCase tipped 100"). Thin wrapper
/// over AVSpeechSynthesizer.
final class SpeechService {
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }
}
