import Foundation
import LiveKit

/// Audio and opt-in camera media. Never persist or log the join grant.
/// One session per call. A session is not reused after `stop()`.
@MainActor
final class CallMediaSession {
    enum Event: Sendable {
        case connected
        case subscriptionsChanged
        case disconnected(reason: String?)
    }

    private let room: Room
    private let relay: Relay
    private var stopped = false

    var remoteAudioCount: Int {
        room.remoteParticipants.values.flatMap { $0.trackPublications.values }
            .filter { $0.kind == .audio && $0.track != nil && !$0.isMuted }.count
    }

    var remoteVideos: [VideoTrack] {
        room.remoteParticipants.values.flatMap { $0.trackPublications.values }
            .filter { $0.source == .camera && !$0.isMuted }
            .compactMap { $0.track as? VideoTrack }
    }

    func setCamera(enabled: Bool) async throws -> VideoTrack? {
        guard !stopped else { throw CancellationError() }
        let publication = try await room.localParticipant.setCamera(enabled: enabled)
        guard !stopped else {
            await room.disconnect()
            throw CancellationError()
        }
        guard enabled else { return nil }
        guard let track = publication?.track as? VideoTrack else {
            try await room.localParticipant.setCamera(enabled: false)
            throw LuxoraAPIError.invalidResponse
        }
        return track
    }

    /// Truthful published microphone state of this session. `start` enables the
    /// microphone, so this only becomes false through `setMicrophone`.
    private(set) var isMicrophoneEnabled = false

    init(onEvent: @escaping @MainActor (Event) -> Void) {
        let relay = Relay(onEvent: onEvent)
        self.relay = relay
        // The delegate is set at construction (the SDK exposes no add/remove
        // API for it). `Relay` forwards SDK callbacks to the main actor.
        room = Room(delegate: relay)
    }

    /// Connects and enables the microphone. Throws if the connection fails or
    /// the microphone cannot be published (permission denied, no input).
    func start(serverURL: String, token: String) async throws {
        try await room.connect(url: serverURL, token: token)
        guard !stopped else {
            await room.disconnect()
            throw CancellationError()
        }
        try await room.localParticipant.setMicrophone(enabled: true)
        guard !stopped else {
            await room.disconnect()
            throw CancellationError()
        }
        isMicrophoneEnabled = true
        relay.emit(.connected)
    }

    /// Publishes the microphone state through the LiveKit session. Throws when
    /// the media session is no longer able to change it; the caller must not
    /// claim a mute state that was not applied.
    func setMicrophone(enabled: Bool) async throws {
        try await room.localParticipant.setMicrophone(enabled: enabled)
        isMicrophoneEnabled = enabled
    }

    /// Leaves the room and releases the microphone and remote audio.
    func stop() async {
        stopped = true
        await room.disconnect()
    }
}

/// Bridges SDK delegate callbacks (called on the SDK's internal thread) to the
/// main actor. It holds no reference back to the session, only the event sink.
private final class Relay: RoomDelegate, @unchecked Sendable {
    private let onEvent: @MainActor (CallMediaSession.Event) -> Void

    init(onEvent: @escaping @MainActor (CallMediaSession.Event) -> Void) {
        self.onEvent = onEvent
    }

    func emit(_ event: CallMediaSession.Event) {
        Task { @MainActor in self.onEvent(event) }
    }

    func room(_: Room, participant _: RemoteParticipant, didSubscribeTrack _: RemoteTrackPublication) {
        emit(.subscriptionsChanged)
    }

    func room(_: Room, participant _: RemoteParticipant, didUnsubscribeTrack _: RemoteTrackPublication) {
        emit(.subscriptionsChanged)
    }

    func room(_: Room, participant _: LiveKit.Participant, trackPublication _: TrackPublication, didUpdateIsMuted _: Bool) {
        emit(.subscriptionsChanged)
    }

    func room(_: Room, didDisconnectWithError error: LiveKitError?) {
        emit(.disconnected(reason: error.map { String(describing: $0) }))
    }
}
