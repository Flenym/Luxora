#if os(iOS)
import AVFoundation
import SwiftUI

/// Telegram-style voice bubble: play/pause, waveform bars and duration.
struct PhoneVoiceMessageView: View {
    let attachment: MessageAttachment
    let cache: AuthenticatedAvatarImageCache?
    var transcriptionAllowed: Bool = false
    var transcript: String?
    var onSubmitTranscript: ((String) -> Void)?

    @State private var player: AVAudioPlayer?
    @State private var request: Task<Void, Never>?
    @State private var isPlaying = false
    @State private var progress: Double = 0
    @State private var failed = false
    @State private var progressTimer: Timer?
    @State private var presentsTranscriptSheet = false
    @State private var draftTranscript = ""

    private var bars: [Int] {
        if let waveform = attachment.waveform, !waveform.isEmpty {
            Array(waveform.prefix(64))
        } else {
            Array(repeating: 96, count: 24)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    toggle()
                } label: {
                    Image(systemName: request != nil ? "xmark" : failed ? "arrow.clockwise" : isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(.white)
                        .background(LuxoraTheme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(request != nil ? "Отменить загрузку" : failed ? "Повторить" : isPlaying ? "Пауза" : "Слушать голосовое")
                .accessibilityIdentifier("voice-message-play")

                VStack(alignment: .leading, spacing: 5) {
                    PhoneWaveformBars(values: bars, progress: progress)
                        .frame(height: 28)
                    Text(statusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let transcript {
                Text(transcript)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("voice-message-transcript")
            } else if transcriptionAllowed, onSubmitTranscript != nil {
                Button {
                    draftTranscript = ""
                    presentsTranscriptSheet = true
                } label: {
                    Label("Добавить расшифровку", systemImage: "text.quote")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(LuxoraTheme.accent)
                .accessibilityIdentifier("voice-message-transcribe")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Голосовое сообщение, \(statusText)")
        .accessibilityIdentifier("voice-message-bubble")
        .onDisappear(perform: stop)
        .onChange(of: attachment.id) { _, _ in stop(); failed = false }
        .sheet(isPresented: $presentsTranscriptSheet) {
            NavigationStack {
                Form {
                    Section {
                        TextField("Текст расшифровки", text: $draftTranscript, axis: .vertical)
                            .lineLimit(3...8)
                            .accessibilityIdentifier("voice-transcript-field")
                    } footer: {
                        Text("Расшифровка вводится вручную и хранится на сервере: её увидят участники чата.")
                    }
                }
                .navigationTitle("Расшифровка")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") { presentsTranscriptSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Сохранить") {
                            presentsTranscriptSheet = false
                            onSubmitTranscript?(draftTranscript)
                        }
                        .disabled(draftTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("voice-transcript-save")
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var statusText: String {
        if request != nil { return "Загрузка…" }
        if failed { return "Не удалось воспроизвести. Повторить" }
        return attachment.formattedDuration ?? attachment.formattedSize
    }

    private func toggle() {
        if request != nil { stop(); return }
        if isPlaying {
            player?.pause()
            progressTimer?.invalidate()
            progressTimer = nil
            isPlaying = false
            return
        }
        request = Task {
            await play()
            if !Task.isCancelled { request = nil }
        }
    }

    private func play() async {
        failed = false
        do {
            if player == nil {
                guard let cache else { throw LuxoraVoiceCacheError.unavailable }
                let data = try await cache.data(for: attachment.downloadPath)
                try Task.checkCancellation()
                guard data.count == attachment.sizeBytes else { throw LuxoraAPIError.invalidResponse }
                player = try AVAudioPlayer(data: data)
            }
            try Task.checkCancellation()
            guard let player, player.prepareToPlay(), player.play() else { throw LuxoraAPIError.invalidResponse }
            isPlaying = true
            progressTimer?.invalidate()
            progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                Task { @MainActor in
                    guard self.isPlaying, let current = self.player, current.duration > 0 else { return }
                    progress = current.currentTime / current.duration
                    if !current.isPlaying { stop() }
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            stop()
            failed = true
        }
    }

    private func stop() {
        request?.cancel()
        request = nil
        progressTimer?.invalidate()
        progressTimer = nil
        player?.stop()
        player = nil
        isPlaying = false
        progress = 0
    }
}

private enum LuxoraVoiceCacheError: Error {
    case unavailable
}

struct PhoneWaveformBars: View {
    let values: [Int]
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    let fraction = Double(index + 1) / Double(max(1, values.count))
                    Capsule()
                        .fill(fraction <= progress ? LuxoraTheme.accent : Color.secondary.opacity(0.35))
                        .frame(width: 3, height: max(4, geometry.size.height * CGFloat(value) / 255))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Inline recording bar shown above the composer while capturing.
struct PhoneVoiceRecordingBar: View {
    let elapsedSeconds: Int
    let levels: [Int]
    let onStop: () -> Void
    let onCancel: () -> Void

    private var elapsedText: String {
        String(format: "%d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
    }

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.red)
                .frame(width: 10, height: 10)
            Text(elapsedText)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
            PhoneWaveformBars(values: Array(levels.suffix(48)), progress: 1)
                .frame(height: 24)
            Spacer(minLength: 4)
            Button(role: .destructive, action: onCancel) {
                Image(systemName: "trash")
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("voice-record-cancel")
            Button(action: onStop) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(LuxoraTheme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("voice-record-stop")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-recording-bar")
    }
}
#endif
