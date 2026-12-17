import XCTest
@testable import LuxoraKit

@MainActor
final class CallsStoreTests: XCTestCase {
    private let me = UUID()
    private let peer = UUID()
    private let callID = UUID()
    private let chatID = UUID()

    private func makeStore() -> CallsStore {
        let store = CallsStore(
            api: LuxoraAPIClient(
                configuration: LuxoraClientConfiguration(
                    apiBaseURL: URL(string: "https://calls-store.invalid")!,
                    realtimeURL: URL(string: "wss://calls-store.invalid/v1/realtime")!
                )
            ),
            accountID: me,
            tokenProvider: { "token" }
        )
        store.mediaEnabled = false
        return store
    }

    private func call(
        state: CallStateValue,
        creator: UUID,
        myStatus: String,
        kind: String = "one_to_one",
        mediaMode: String = "audio",
        revision: Int = 1,
        endReason: String? = nil,
        myAcceptedAtMs: Int? = nil,
        createdAtMs: Int = 1_700_000_000_000,
        updatedAtMs: Int = 1_700_000_100_000,
        endedAtMs: Int? = nil
    ) -> APICall {
        APICall(
            callId: callID,
            chatId: chatID,
            kind: kind,
            mediaMode: mediaMode,
            state: state,
            revision: revision,
            epoch: 1,
            creatorMemberId: creator,
            participants: [
                APICallParticipant(
                    membershipId: UUID(),
                    memberId: creator,
                    role: "host",
                    status: "accepted",
                    acceptedAtMs: nil
                ),
                APICallParticipant(
                    membershipId: UUID(),
                    memberId: me,
                    role: "member",
                    status: myStatus,
                    acceptedAtMs: myAcceptedAtMs
                ),
            ],
            endReason: endReason,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs,
            endedAtMs: endedAtMs
        )
    }

    func testInvitedCalleeSeesIncomingCall() {
        let store = makeStore()
        store.apply(call(state: .ringing, creator: peer, myStatus: "ringing"))

        XCTAssertEqual(store.incomingCall?.callId, callID)
        XCTAssertEqual(store.activeCall?.callId, callID)
    }

    func testMediaSourcesRequireAcceptedMembershipAndKnownMode() {
        let accepted = call(state: .connecting, creator: peer, myStatus: "accepted")
        XCTAssertEqual(CallsStore.sources(for: accepted, accountID: me), ["microphone"])
        XCTAssertNil(CallsStore.sources(for: accepted, accountID: UUID()))
        for status in ["invited", "ringing", "left", "removed"] {
            let blocked = call(state: .active, creator: peer, myStatus: status, mediaMode: "video")
            XCTAssertNil(CallsStore.sources(for: blocked, accountID: me))
        }
        let video = call(state: .active, creator: peer, myStatus: "active", mediaMode: "video")
        XCTAssertEqual(CallsStore.sources(for: video, accountID: me), ["microphone", "camera"])
        let unknown = call(state: .active, creator: peer, myStatus: "active", mediaMode: "unknown")
        XCTAssertNil(CallsStore.sources(for: unknown, accountID: me))
    }

    func testCameraStaysOffBeforeJoinAndStaleRingDoesNotReplaceActiveVideo() async {
        let store = makeStore()
        store.apply(call(state: .active, creator: peer, myStatus: "active", mediaMode: "video", revision: 5))
        store.apply(call(state: .ringing, creator: peer, myStatus: "ringing", mediaMode: "video"))
        XCTAssertNil(store.incomingCall)
        XCTAssertEqual(store.presentedCall?.revision, 5)
        await store.toggleCamera()
        XCTAssertNil(store.localVideo)
        store.stopMedia()
        XCTAssertNil(store.presentedCall)
        XCTAssertTrue(store.remoteVideos.isEmpty)
    }

    func testCreatorNeverSeesOwnCallAsIncoming() {
        let store = makeStore()
        store.apply(call(state: .ringing, creator: me, myStatus: "accepted"))

        XCTAssertNil(store.incomingCall)
        XCTAssertEqual(store.activeCall?.callId, callID)
    }

    func testEndedCallClearsActiveAndIncoming() {
        let store = makeStore()
        store.apply(call(state: .ringing, creator: peer, myStatus: "ringing"))
        store.apply(call(state: .ended, creator: peer, myStatus: "left", revision: 3))
        store.apply(call(state: .active, creator: peer, myStatus: "active", revision: 2))
        store.apply(call(state: .ringing, creator: peer, myStatus: "ringing"))

        XCTAssertNil(store.incomingCall)
        XCTAssertNil(store.activeCall)
    }

    func testGroupHostIsDistinctFromDirectCallerAndOrdinaryParticipant() {
        let store = makeStore()
        store.apply(call(state: .active, creator: me, myStatus: "accepted"))
        XCTAssertFalse(store.isGroupHost)
        store.apply(call(state: .active, creator: me, myStatus: "accepted", kind: "group", revision: 2))
        XCTAssertTrue(store.isGroupHost)
        let guest = makeStore()
        guest.apply(call(state: .active, creator: peer, myStatus: "active", kind: "group"))
        XCTAssertFalse(guest.isGroupHost)
    }

    func testGroupKeepsRunningForOthersAfterLocalDeparture() {
        for status in ["left", "declined", "kicked", "revoked"] {
            let store = makeStore()
            let live = call(state: .active, creator: peer, myStatus: "active", kind: "group")
            store.apply(live)
            XCTAssertNotNil(store.presentedCall)
            store.apply(call(state: .active, creator: peer, myStatus: status, kind: "group", revision: 2))
            store.apply(live)
            XCTAssertNil(store.presentedCall)
            XCTAssertTrue(store.canStartCall)
        }
    }

    func testHangupConflictRequiresANewerLiveSnapshot() {
        let initial = call(state: .connecting, creator: peer, myStatus: "accepted", revision: 2)
        XCTAssertFalse(CallsStore.canRetryHangup(initial, latest: initial))
        for state in [CallStateValue.ending, .ended] {
            let latest = call(state: state, creator: peer, myStatus: "left", revision: 3)
            XCTAssertFalse(CallsStore.canRetryHangup(initial, latest: latest))
        }
        let active = call(state: .active, creator: peer, myStatus: "active", revision: 3)
        XCTAssertTrue(CallsStore.canRetryHangup(initial, latest: active))
    }

    func testMediaJoinsOnlyWhenConnectingOrActive() {
        // Voice is requested only once the server has connected the call.
        XCTAssertFalse(CallsStore.mediaStates.contains(.created))
        XCTAssertFalse(CallsStore.mediaStates.contains(.ringing))
        XCTAssertTrue(CallsStore.mediaStates.contains(.connecting))
        XCTAssertTrue(CallsStore.mediaStates.contains(.active))
        XCTAssertFalse(CallsStore.mediaStates.contains(.ended))
    }

    func testAcceptedCalleeIsNotIncomingAnymore() {
        let store = makeStore()
        store.apply(call(state: .ringing, creator: peer, myStatus: "ringing"))
        store.apply(call(state: .connecting, creator: peer, myStatus: "accepted", revision: 2))

        XCTAssertNil(store.incomingCall)
        XCTAssertEqual(store.activeCall?.state, .connecting)
    }
}

final class CallRealtimeDecoderTests: XCTestCase {
    private let callID = UUID()
    private let chatID = UUID()

    private func frame(eventKeys: Set<String>? = nil, state: String = "ringing") -> Data {
        let event: [String: Any] = [
            "type": "call.state.changed",
            "callId": callID.uuidString.lowercased(),
            "chatId": chatID.uuidString.lowercased(),
            "state": state,
            "revision": 2,
            "occurredAt": "2026-10-10T10:00:00.000Z",
        ]
        let filtered = eventKeys.map { keys in event.filter { keys.contains($0.key) } } ?? event
        let object: [String: Any] = [
            "type": "dispatch",
            "sequence": 7,
            "cursor": "luxora-rt1.abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ.0123456789abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ",
            "event": filtered,
        ]
        return try! JSONSerialization.data(withJSONObject: object)
    }

    func testDecodesCallStateChange() throws {
        let decoded = try XCTUnwrap(CallRealtimeFrameDecoder.decode(frame()))

        XCTAssertEqual(decoded.callID, callID)
        XCTAssertEqual(decoded.chatID, chatID)
        XCTAssertEqual(decoded.state, .ringing)
        XCTAssertEqual(decoded.revision, 2)
        XCTAssertEqual(decoded.sequence, 7)
    }

    func testIgnoresOtherEventTypes() throws {
        let other = try JSONSerialization.data(withJSONObject: [
            "type": "dispatch",
            "sequence": 1,
            "cursor": "luxora-rt1.abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ.0123456789abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ",
            "event": ["type": "message.created"],
        ])
        XCTAssertNil(try CallRealtimeFrameDecoder.decode(other))
    }

    func testRejectsUnexpectedEventFields() {
        // A media-bearing field must never be accepted into the call model.
        let leaking = frame(eventKeys: nil)
        var object = try! JSONSerialization.jsonObject(with: leaking) as! [String: Any]
        var event = object["event"] as! [String: Any]
        event["roomName"] = "room-abc"
        object["event"] = event
        let data = try! JSONSerialization.data(withJSONObject: object)

        XCTAssertThrowsError(try CallRealtimeFrameDecoder.decode(data))
    }
}
