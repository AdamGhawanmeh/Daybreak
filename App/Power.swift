import AVFoundation
import WakeCore
import SwiftUI

@MainActor final class Power: ObservableObject {
    private let voice = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var occurrence: UUID?
    func stop() {
        occurrence = nil
        timer?.invalidate(); timer = nil
        voice.stopSpeaking(at:.immediate)
        player?.stop(); player = nil
    }
    func start(_ a: Occurrence) {
        guard occurrence != a.id else {return}
        stop()
        guard a.rule.spoken == true || a.rule.crescendo == true else {return}
        occurrence = a.id
        if a.rule.crescendo == true, let url = Bundle.main.url(forResource:a.rule.tone ?? "Pulse",withExtension:"wav") {
            player = try? AVAudioPlayer(contentsOf:url)
            player?.volume = 0.05
            player?.numberOfLoops = -1
            player?.play()
            player?.setVolume(0.85,fadeDuration:30)
        }
        if a.rule.spoken == true {
            say(a.rule.title)
            timer = Timer.scheduledTimer(withTimeInterval:30,repeats:true){ [weak self] _ in
                Task { @MainActor in self?.say(a.rule.title) }
            }
        }
    }
    private func say(_ title: String) {
        guard occurrence != nil else {return}
        voice.speak(AVSpeechUtterance(string:"\(title). \(Date().formatted(date:.omitted,time:.shortened))"))
    }
}
