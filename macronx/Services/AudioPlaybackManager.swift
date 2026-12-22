import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class AudioPlaybackManager {
    private static let levelHistoryCount = 96
    private static let waveformBucketCount = 80

    private(set) var activeAttachmentID: Int64?
    private(set) var isPlaying = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var volume: Float = 1.0
    private(set) var peaks: [Float] = []
    private(set) var liveLevels: [Float] = []
    private(set) var lastError: String?

    private var player: AVAudioPlayer?
    private var pollTask: Task<Void, Never>?
    private var peakTask: Task<Void, Never>?
    private var tempFileURL: URL?

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    func loadAndPlay(attachmentID: Int64, data: Data, filename: String) {
        if activeAttachmentID == attachmentID, player != nil {
            togglePlayPause()
            return
        }

        stop()
        lastError = nil

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            lastError = "Audio session error: \(error.localizedDescription)"
        }

        do {
            let audioPlayer = try AVAudioPlayer(data: data)
            audioPlayer.isMeteringEnabled = true
            audioPlayer.volume = volume
            audioPlayer.prepareToPlay()
            audioPlayer.play()

            self.player = audioPlayer
            self.activeAttachmentID = attachmentID
            self.duration = audioPlayer.duration
            self.currentTime = audioPlayer.currentTime
            self.isPlaying = audioPlayer.isPlaying
            self.peaks = []
            self.liveLevels = []

            startPolling()
            extractPeaksInBackground(attachmentID: attachmentID, data: data, filename: filename)
        } catch {
            self.lastError = "Unsupported audio format: \(error.localizedDescription)"
            stop()
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            pollTask?.cancel()
            pollTask = nil
        } else {
            if player.currentTime >= player.duration, player.duration > 0 {
                player.currentTime = 0
                currentTime = 0
            }
            player.play()
            isPlaying = true
            startPolling()
        }
    }

    func seek(by delta: TimeInterval) {
        seek(to: currentTime + delta)
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = min(max(time, 0), max(player.duration, 0))
        player.currentTime = clamped
        currentTime = clamped
    }

    func seek(toFraction fraction: Double) {
        guard duration > 0 else { return }
        let clamped = min(max(fraction, 0), 1)
        seek(to: duration * clamped)
    }

    func setVolume(_ newVolume: Float) {
        let clamped = min(max(newVolume, 0), 1)
        volume = clamped
        player?.volume = clamped
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        peakTask?.cancel()
        peakTask = nil

        player?.stop()
        player = nil

        activeAttachmentID = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        peaks = []
        liveLevels = []

        if let tempFileURL {
            try? FileManager.default.removeItem(at: tempFileURL)
            self.tempFileURL = nil
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let player = self.player else { break }

                self.currentTime = player.currentTime
                self.duration = player.duration
                self.isPlaying = player.isPlaying

                if player.isPlaying {
                    player.updateMeters()
                    let db = player.averagePower(forChannel: 0)
                    // Normalize dBFS (-60...0) into 0...1 range for visual level bars.
                    let normalized = Self.normalizeDecibels(db)
                    var updated = self.liveLevels
                    if updated.count >= Self.levelHistoryCount {
                        updated.removeFirst(updated.count - Self.levelHistoryCount + 1)
                    }
                    updated.append(normalized)
                    self.liveLevels = updated
                } else if self.duration > 0 && self.currentTime >= self.duration - 0.05 {
                    self.currentTime = self.duration
                    break
                }

                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    private func extractPeaksInBackground(attachmentID: Int64, data: Data, filename: String) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacronXAudioPeaks", isDirectory: true)
        let safeExt = URL(fileURLWithPath: filename).pathExtension
        let fileURL = dir.appendingPathComponent(
            safeExt.isEmpty ? "\(attachmentID)-\(UUID().uuidString)" : "\(attachmentID)-\(UUID().uuidString).\(safeExt)"
        )
        self.tempFileURL = fileURL

        let buckets = Self.waveformBucketCount
        peakTask?.cancel()
        peakTask = Task.detached(priority: .utility) { [weak self] in
            defer { try? FileManager.default.removeItem(at: fileURL) }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try data.write(to: fileURL, options: .atomic)
                let computed = Self.computePeaks(from: fileURL, bucketCount: buckets)
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.activeAttachmentID == attachmentID else { return }
                    self.peaks = computed
                }
            } catch {
                // Keep empty peaks gracefully if file cannot be decoded into PCM.
            }
        }
    }

    nonisolated private static func normalizeDecibels(_ db: Float) -> Float {
        guard db.isFinite else { return 0 }
        let minDb: Float = -55
        if db <= minDb { return 0 }
        if db >= 0 { return 1 }
        return (db - minDb) / abs(minDb)
    }

    nonisolated private static func computePeaks(from url: URL, bucketCount: Int) -> [Float] {
        guard bucketCount > 0,
              let file = try? AVAudioFile(forReading: url) else {
            return []
        }

        let format = file.processingFormat
        let totalFrames = AVAudioFrameCount(max(file.length, 0))
        guard totalFrames > 0 else { return [] }

        let framesPerBucket = max(Int(file.length) / bucketCount, 1)
        let chunkSize: AVAudioFrameCount = 4096
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
            return []
        }

        var peaks = Array(repeating: Float(0), count: bucketCount)
        var processedFrames = 0
        let channels = Int(format.channelCount)

        while processedFrames < Int(file.length) {
            do {
                try file.read(into: buffer, frameCount: chunkSize)
            } catch {
                break
            }
            let readCount = Int(buffer.frameLength)
            if readCount == 0 { break }

            if let channelData = buffer.floatChannelData {
                for frame in 0..<readCount {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        sum += channelData[ch][frame]
                    }
                    let mono = abs(sum / Float(max(channels, 1)))
                    let bucket = min((processedFrames + frame) / framesPerBucket, bucketCount - 1)
                    if mono > peaks[bucket] {
                        peaks[bucket] = mono
                    }
                }
            }
            processedFrames += readCount
        }

        let maxPeak = max(peaks.max() ?? 0, 0.05)
        return peaks.map { min(max($0 / maxPeak, 0.06), 1.0) }
    }
}
