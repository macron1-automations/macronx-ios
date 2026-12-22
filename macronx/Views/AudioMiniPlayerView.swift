import SwiftUI

struct AudioMiniPlayerView: View {
    let attachment: Attachment
    let audio: AudioPlaybackManager
    let isActive: Bool
    let isLoaded: Bool
    let loadState: AssetLoadState?
    let onPlayPause: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !isActive {
                inactiveContent
            } else {
                activeContent
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))
    }

    @ViewBuilder
    private var inactiveContent: some View {
        HStack(spacing: 10) {
            Button(action: onPlayPause) {
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(.cyan)
            }
            .buttonStyle(.plain)
            .disabled(loadState == .loading)

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.sanitizedFilename)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)

                switch loadState {
                case .loading:
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Loading audio…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case .failed(let message):
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                case .ready:
                    Text("Ready — tap to play")
                        .font(.caption)
                        .foregroundStyle(.cyan)
                case nil:
                    Text("Tap play to load & stream")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            if case .failed = loadState {
                Button("Retry", action: onRetry)
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private var activeContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Transport header + elapsed/total
            HStack(spacing: 10) {
                Button(action: onPlayPause) {
                    Image(systemName: audio.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.cyan)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(audio.isPlaying ? "Pause audio" : "Play audio")

                VStack(alignment: .leading, spacing: 2) {
                    Text(attachment.sanitizedFilename)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(Formatting.duration(audio.currentTime))
                            .foregroundStyle(.cyan)
                        Text("/")
                            .foregroundStyle(.tertiary)
                        Text(Formatting.duration(audio.duration))
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption.monospacedDigit().weight(.medium))
                }

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Button {
                        audio.seek(by: -5)
                    } label: {
                        Image(systemName: "gobackward.5")
                            .font(.callout)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Seek back 5 seconds")

                    Button {
                        audio.seek(by: 5)
                    } label: {
                        Image(systemName: "goforward.5")
                            .font(.callout)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Seek forward 5 seconds")
                }
            }

            // Interactive waveform overview with playhead
            WaveformOverviewView(
                peaks: audio.peaks,
                progress: audio.progress
            ) { fraction in
                audio.seek(toFraction: fraction)
            }
            .frame(height: 44)

            // Live level visualization history
            if !audio.liveLevels.isEmpty {
                LiveLevelStripView(levels: audio.liveLevels)
                    .frame(height: 18)
            }

            // Volume slider
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { Double(audio.volume) },
                        set: { audio.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
                .tint(.cyan)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct WaveformOverviewView: View {
    let peaks: [Float]
    let progress: Double
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let height = max(geometry.size.height, 1)
            let bars = peaks.isEmpty ? Array(repeating: Float(0.25), count: 48) : peaks
            let spacing: CGFloat = 2
            let barWidth = max((width - spacing * CGFloat(max(bars.count - 1, 0))) / CGFloat(max(bars.count, 1)), 1.5)

            ZStack(alignment: .leading) {
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { index, peak in
                        let barFraction = Double(index) / Double(max(bars.count, 1))
                        let isPlayed = barFraction <= progress
                        Capsule()
                            .fill(isPlayed ? Color.cyan : Color.secondary.opacity(0.32))
                            .frame(width: barWidth, height: max(height * CGFloat(peak), 3))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                // Playhead line
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2, height: height)
                    .offset(x: min(max(CGFloat(progress) * width - 1, 0), max(width - 2, 0)))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = Double(value.location.x / width)
                        onSeek(min(max(fraction, 0), 1))
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Audio waveform")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

private struct LiveLevelStripView: View {
    let levels: [Float]

    var body: some View {
        GeometryReader { geometry in
            let count = max(levels.count, 1)
            let barWidth = max((geometry.size.width - CGFloat(count - 1)) / CGFloat(count), 1)

            HStack(alignment: .bottom, spacing: 1) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Capsule()
                        .fill(Color.purple.opacity(0.85))
                        .frame(width: barWidth, height: max(geometry.size.height * CGFloat(level), 2))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }
}
