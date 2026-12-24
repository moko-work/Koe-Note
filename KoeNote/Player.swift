import AVFoundation
import Foundation

@MainActor
final class Player: NSObject, ObservableObject {
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var rate: Float = 1.0

    private var audioPlayer: AVAudioPlayer?
    private var timerTask: Task<Void, Never>?

    func load(_ url: URL) {
        stopTimer()
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.enableRate = true
            player.rate = rate
            player.prepareToPlay()
            audioPlayer = player
            duration = player.duration
        } catch {
            audioPlayer = nil
        }
    }

    func play(from time: Double? = nil) {
        guard let audioPlayer else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
        }
        if let time {
            audioPlayer.currentTime = min(max(time, 0), max(duration, 0))
            currentTime = audioPlayer.currentTime
        } else if duration > 0 && audioPlayer.currentTime >= duration - 0.05 {
            audioPlayer.currentTime = 0
            currentTime = 0
        }
        audioPlayer.enableRate = true
        audioPlayer.rate = rate
        if audioPlayer.play() {
            isPlaying = true
            startTimer()
        } else {
            isPlaying = false
        }
    }

    func pause() {
        audioPlayer?.pause()
        isPlaying = false
        stopTimer()
        if let audioPlayer {
            currentTime = audioPlayer.currentTime
        }
    }

    func stop() {
        audioPlayer?.stop()
        audioPlayer?.currentTime = 0
        isPlaying = false
        currentTime = 0
        stopTimer()
    }

    func seek(_ time: Double) {
        let clamped = min(max(time, 0), max(duration, 0))
        audioPlayer?.currentTime = clamped
        currentTime = clamped
    }

    func setRate(_ rate: Float) {
        self.rate = min(max(rate, 0.5), 2.0)
        audioPlayer?.enableRate = true
        audioPlayer?.rate = self.rate
    }

    private func startTimer() {
        stopTimer()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self, self.isPlaying, let player = self.audioPlayer else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying {
                    self.isPlaying = false
                    return
                }
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }
}

extension Player: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPlaying = false
            self.currentTime = self.duration
            self.stopTimer()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPlaying = false
            self.stopTimer()
        }
    }
}
