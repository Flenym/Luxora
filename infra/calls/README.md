# Luxora calls infrastructure harness

**Public release:** Beta-0.1  
**Owner and developer:** Flenym

This directory is a local, loopback-only SFU/TURN configuration probe. It does
not implement Luxora call records, authorization, invitations, ringing,
membership epochs, call tokens, push, screen sharing, media E2EE, or a client.
No surface may describe calls as working because these containers start.

The pinned components are:

- LiveKit Server `v1.14.1` as the SFU and WebRTC signaling/media transport;
- a local TURN relay image built from `tools/coturn/Dockerfile` (pinned Alpine
  3.24.3 base + distribution coturn) using time-limited REST credentials. The
  published `coturn/coturn:*-alpine3.24` tags still bundle
  `brotli-libs 1.2.0-r1`, which the security gate flags as CRITICAL
  (`CVE-2026-111497`, fixed in `1.2.1-r0`), so the relay is built locally from
  the patched base instead. This is a local development harness component,
  never shipped to users;
- image index digests recorded in `docker-compose.calls.yml` for reproducible
  multi-architecture resolution.

## Browser media verification

Build the API and web app and install tools/web-e2e as in node.yml.
On Windows with Docker Desktop, PowerShell 7 and Chrome, use a dedicated
checkout with the default Compose project and ports available. The initializer
creates ignored random local keys and refuses to overwrite an existing file.
Skip initialization when reusing the matching local harness.

```powershell
node tools/web-e2e/init-calls.mjs
docker compose --env-file data/qa/media-local.env -f docker-compose.calls.yml up -d --wait --wait-timeout 90
docker compose --env-file data/qa/media-local.env -f docker-compose.calls.yml cp tls:/data/caddy/pki/authorities/local/root.crt "$env:TEMP/luxora-livekit-local.crt"
$env:NODE_EXTRA_CA_CERTS="$env:TEMP/luxora-livekit-local.crt"
npm --prefix tools/web-e2e run test:calls
```

Set the certificate variable only in the test shell. The test starts its own
API on 8080 and Vite on 4176, creates two synthetic accounts and uses Chrome
test devices with real WebRTC tracks. It checks playback, video frames,
signed webhook state, mute controls and hangup, then closes the clients
and ephemeral API. Screenshots are under tools/web-e2e/artifacts/calls.
Windows uses host.docker.internal for webhook delivery. The GitHub Linux
runner uses the isolated Docker bridge gateway 172.31.80.1. No public webhook,
system trust changes or provider keys are needed. To stop the local harness
after testing, use the same Compose command with `down` instead of `up`.

## Separate iPhone preview on Windows

Use `pwsh -NoProfile -File scripts/start-iphone-preview.ps1` after building
the API. The launcher uses 127.0.0.1:2222, per-user DPAPI keys and separate
state under %LOCALAPPDATA%/Luxora/iphone-preview. Keep the keys with the data.
It refuses to replace a listener. No shared development OTP or admin token
is provisioned. The launcher prints the child PID for shutdown.

The optional `-WithMedia` needs the local relay above and an ignored
`data/media.env` with LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET
for a managed LiveKit project. iOS negotiates ICE with LiveKit. The auxiliary
loopback relay cannot serve external devices. Verify external HTTPS, WSS,
provider ICE and signed webhook delivery separately before remote testing.
The launcher does not publish ports or start CloudPub. See ADR-0003.

## Validate configuration

```bash
cp infra/calls/environment.example infra/calls/.env.calls
# Replace both placeholder secrets, for example with independent output from:
# openssl rand -base64 48 | tr '+/' '-_' | tr -d '='

docker compose \
  --env-file infra/calls/.env.calls \
  -f docker-compose.calls.yml \
  config --quiet
```

## Start the local probe

```bash
docker compose \
  --env-file infra/calls/.env.calls \
  -f docker-compose.calls.yml \
  up --detach

curl --fail http://127.0.0.1:6789/metrics >/dev/null
curl --fail http://127.0.0.1:9641/metrics >/dev/null
```

For a disposable end-to-end infrastructure probe, run:

```bash
infra/calls/smoke.sh
```

The smoke script keeps independent random credentials in its own process,
uses a unique Compose project, waits for both healthchecks, verifies both
metrics endpoints, proves that coturn accepts a REST credential derived from
the configured secret and rejects one derived from a wrong secret, and then
removes only its own containers/network. This is allocation/authentication
evidence—not a media-quality or Luxora call-control test.

The API/signaling endpoint is bound to `127.0.0.1:7880`; TURN is bound to
loopback on port `3478`; metrics are loopback-only. The small relay range is a
test constraint, not production capacity. UDP/TCP TURN is intentionally
unencrypted only on this same-machine harness. Production requires public DNS,
TLS/TURN-TLS, real public IP mapping, firewall/L4 configuration, multiple
failure domains, capacity evidence, secret management, abuse controls, and no
loopback port publishing.

Stop without deleting unrelated Docker state:

```bash
docker compose \
  --env-file infra/calls/.env.calls \
  -f docker-compose.calls.yml \
  down
```

Canonical control-plane and release gates are defined in
[`docs/specs/CALLS_PLATFORM.md`](../../docs/specs/CALLS_PLATFORM.md).
