# ADR-0003 — iPhone access to the isolated preview

2026-12-17 · Proposed for Beta-0.1 testing

An externally reachable preview cannot use the shared development SMS code.
Keep phone authentication disabled there unless an actual provider is configured.
Select the existing username/password screen only when the server explicitly
advertises password support and no phone support. Failed phone verification
never changes authentication method. Server checks, token rotation, Keychain
and registration policies remain unchanged.

Use an isolated database, independent secrets, no admin token and loopback HTTP
behind the existing HTTPS tunnel. Verify the advertised capabilities through
the public endpoint. Stop publishing if the served configuration is wrong.
Use existing LiveKit grants only for accepted calls. Camera capture requires
an explicit control in the video call. The cloud service can access media.
Real-device and external relay/webhook verification are separate release gates.
