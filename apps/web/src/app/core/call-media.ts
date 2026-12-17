/**
 * Isolated call-media adapter for the Luxora web messenger.
 *
 * Truth rules: the Beta-0.1 QA server runs with `features.calls=false` and its
 * `POST /v1/calls/:id/join-grant` answers `503 SERVICE_UNAVAILABLE`. In that
 * configuration the messenger never claims connected audio/video; call state
 * stays `media:"unavailable"` with an explicit reason.
 *
 * The LiveKit path below is only entered when capabilities advertise calls and
 * a join grant succeeded. `livekit-client` is loaded with a dynamic import so
 * the marketing/messenger bundle does not ship it for the default build.
 */
import type { CallMediaState, MediaMode } from "../contract";
import type { JoinGrant } from "./api";

export interface CallMediaConnectInput {
  grant: JoinGrant;
  mediaMode: MediaMode;
  signal: AbortSignal;
  onTracks(tracks: MediaStreamTrack[]): void;
  onStateChange(state: CallMediaState, error?: string): void;
}

export interface CallMediaConnection {
  disconnect(): Promise<void>;
  setMuted(muted: boolean): Promise<void>;
}

export interface CallMediaAdapter {
  readonly label: string;
  connect(input: CallMediaConnectInput): Promise<CallMediaConnection>;
}

export class CallMediaUnavailableError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "CallMediaUnavailableError";
  }
}

/**
 * Honest fallback: the server advertised calls but no media plane is wired in
 * this client build. It never fakes a connection.
 */
export class UnavailableCallMediaAdapter implements CallMediaAdapter {
  readonly label = "unavailable";

  async connect(input: CallMediaConnectInput): Promise<CallMediaConnection> {
    input.onStateChange("unavailable", "The media plane is not configured in this build");
    throw new CallMediaUnavailableError("The media plane is not configured in this build");
  }
}

/** Minimal LiveKit adapter, only reachable when the server proves calls work. */
export class LiveKitCallMediaAdapter implements CallMediaAdapter {
  readonly label = "livekit";

  async connect(input: CallMediaConnectInput): Promise<CallMediaConnection> {
    input.onStateChange("connecting");
    let room: import("livekit-client").Room | null = null;
    const stop = () => { void room?.disconnect().catch(() => undefined); };
    try {
      const livekit = await import("livekit-client");
      input.signal.throwIfAborted();
      const activeRoom = new livekit.Room();
      room = activeRoom;
      const tracks = new Set<MediaStreamTrack>();
      const publish = () => {
        if (!input.signal.aborted) input.onTracks([...tracks]);
      };
      activeRoom.on(livekit.RoomEvent.TrackSubscribed, (track) => {
        if (track.kind === livekit.Track.Kind.Video && input.mediaMode !== "video") return;
        tracks.add(track.mediaStreamTrack);
        publish();
      });
      activeRoom.on(livekit.RoomEvent.TrackUnsubscribed, (track) => {
        tracks.delete(track.mediaStreamTrack);
        publish();
      });
      activeRoom.on(livekit.RoomEvent.Disconnected, () => {
        tracks.clear();
        publish();
        if (!input.signal.aborted) input.onStateChange("failed", "The call media connection ended");
      });
      input.signal.addEventListener("abort", stop, { once: true });
      await activeRoom.connect(input.grant.serverUrl, input.grant.token);
      input.signal.throwIfAborted();
      await activeRoom.localParticipant.setMicrophoneEnabled(true);
      input.signal.throwIfAborted();
      if (input.mediaMode === "video") {
        await activeRoom.localParticipant.setCameraEnabled(true);
        input.signal.throwIfAborted();
      }
      input.onStateChange("connected");
      return {
        async disconnect() {
          input.signal.removeEventListener("abort", stop);
          await activeRoom.disconnect();
        },
        async setMuted(muted: boolean) {
          await activeRoom.localParticipant.setMicrophoneEnabled(!muted);
        }
      };
    } catch (error) {
      input.signal.removeEventListener("abort", stop);
      if (room !== null) {
        try {
          await room.disconnect();
        } catch {
          // best-effort teardown
        }
      }
      const message = error instanceof Error && error.message.length > 0
        ? error.message
        : "Could not start the call media connection";
      input.onStateChange("failed", message);
      throw new CallMediaUnavailableError(message);
    }
  }
}

/** Adapter factory used by the provider when capabilities allow calls. */
export function createCallMediaAdapter(mediaPlaneSupported: boolean): CallMediaAdapter {
  return mediaPlaneSupported ? new LiveKitCallMediaAdapter() : new UnavailableCallMediaAdapter();
}
