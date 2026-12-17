#if os(iOS)
import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

/// The system camera offers retake and review. Confirming adds a draft only.
struct PhoneCircleCamera: UIViewControllerRepresentable {
    let finish: (PendingMediaAttachment?, String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = [UTType.movie.identifier]
        camera.cameraCaptureMode = .video
        if UIImagePickerController.isCameraDeviceAvailable(.front) { camera.cameraDevice = .front }
        camera.videoMaximumDuration = 60
        camera.videoQuality = .typeMedium
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_: UIImagePickerController, context _: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (PendingMediaAttachment?, String?) -> Void

        init(finish: @escaping (PendingMediaAttachment?, String?) -> Void) {
            self.finish = finish
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) { finish(nil, nil) }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let url = info[.mediaURL] as? URL, url.isFileURL else {
                finish(nil, "Не удалось получить запись.")
                return
            }
            picker.view.isUserInteractionEnabled = false
            Task {
                do {
                    let media = try await Self.loadRecording(url)
                    finish(media, nil)
                } catch {
                    finish(nil, "Не удалось прочитать видео. Запишите ролик до минуты и до 25 МБ.")
                }
            }
        }

        nonisolated static func loadRecording(_ url: URL) async throws -> PendingMediaAttachment {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let ext = url.pathExtension.lowercased()
            guard (1...26_214_400).contains(size), ["mov", "mp4"].contains(ext) else {
                throw LuxoraAPIError.invalidResponse
            }
            let asset = AVURLAsset(url: url)
            let seconds = try await asset.load(.duration).seconds
            guard seconds.isFinite, seconds > 0, seconds <= 60.1,
                  try await !asset.loadTracks(withMediaType: .video).isEmpty,
                  try await !asset.loadTracks(withMediaType: .audio).isEmpty
            else { throw LuxoraAPIError.invalidResponse }
            return PendingMediaAttachment(
                kind: "video_message", fileName: "circle.\(ext)",
                mimeType: ext == "mov" ? "video/quicktime" : "video/mp4",
                data: try Data(contentsOf: url), durationMs: max(1, Int(seconds * 1000))
            )
        }
    }
}

struct PhoneVideoMessage: View {
    let attachment: MessageAttachment
    let cache: AuthenticatedAvatarImageCache?
    @State private var player: AVPlayer?
    @State private var file: URL?
    @State private var loading = false
    @State private var failed = false
    @State private var request: Task<Void, Never>?

    private var circle: Bool { attachment.kind == "video_message" }

    var body: some View {
        ZStack {
            Color.black.opacity(0.65)
            if let player {
                VideoPlayer(player: player)
                    .accessibilityLabel(circle ? "Видеосообщение" : "Видео")
                    .onReceive(NotificationCenter.default.publisher(
                        for: AVPlayerItem.failedToPlayToEndTimeNotification, object: player.currentItem
                    )) { _ in
                        releasePlayer()
                        failed = true
                    }
            } else if loading {
                ProgressView().tint(.white)
            } else {
                Button(action: load) {
                    VStack(spacing: 8) {
                        Image(systemName: failed ? "arrow.clockwise.circle" : "play.circle.fill")
                            .font(.system(size: 46))
                        Text(failed ? "Повторить" : (attachment.formattedDuration ?? attachment.formattedSize))
                            .font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(.white)
                }
                .accessibilityLabel(failed ? "Не удалось открыть видео. Повторить" : "Воспроизвести видео")
                .accessibilityIdentifier("message-video-play")
            }
        }
        .aspectRatio(circle ? 1 : 16 / 9, contentMode: .fit)
        .frame(maxWidth: circle ? 218 : 300)
        .clipShape(RoundedRectangle(cornerRadius: circle ? 200 : 16))
        .onDisappear { releasePlayer() }
        .onChange(of: attachment.id) { _, _ in releasePlayer(); failed = false }
    }

    private func load() {
        guard !loading else { return }
        loading = true
        failed = false
        request = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                guard let cache, attachment.sizeBytes <= 26_214_400 else { throw LuxoraAPIError.invalidResponse }
                let bytes = try await cache.data(for: attachment.downloadPath)
                try Task.checkCancellation()
                guard bytes.count == attachment.sizeBytes else { throw LuxoraAPIError.invalidResponse }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(attachment.mimeType == "video/quicktime" ? "mov" : "mp4")
                try bytes.write(to: url, options: [.atomic, .completeFileProtection])
                file = url
                let asset = AVURLAsset(url: url)
                let playable = try await asset.load(.isPlayable)
                try Task.checkCancellation()
                guard playable else { throw LuxoraAPIError.invalidResponse }
                let playback = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                player = playback
                playback.play()
            } catch {
                guard !Task.isCancelled else { return }
                releasePlayer()
                failed = true
            }
        }
    }

    private func releasePlayer() {
        request?.cancel()
        request = nil
        player?.pause()
        player = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        loading = false
    }
}
#endif
