# Luxora — development handoff

Owner: Flenym · Public release: Beta-0.1 · Handoff: 2026-12-17

## Verified repository baseline
- Reviewed main and merge commit be9eb300f9713560bcdc2b78649638501c36cffc (PR #110, engineering completeness). GitHub Actions reported success for Node, Web and Desktop; Apple Swift; Apple IPA; Security and container on that merge commit. See https://github.com/Flenym/Luxora/commit/be9eb300f9713560bcdc2b78649638501c36cffc and repository Actions.
- P0-01 complete on branch `codex/server-baseline-replay` from `599c20d`. PROJECT_STATE.md and TODO.md now distinguish the merged PR from historical evidence.
- Historical recorded evidence (not rerun for this handoff): API 759 tests across 104 files, web 49 unit tests and 17/17 browser checks, 8/8 selected iOS simulator UI tests, local calls media 18/18 browser and 14/14 API probe. See PROJECT_STATE.md for scope and limitations.
- Server: Node 22/Fastify, SQLite WAL, Zod protocol, durable realtime V2, auth and device sessions, messaging/community/media foundations. Calls are locally verified with configured LiveKit/TURN, not production-ready or E2EE.
- iPhone: SwiftUI/LuxoraKit, Keychain and API-connected flows; in-memory store and incomplete offline, media, reconciliation and push behavior. Web /app is a developer preview; Electron runs it in a hardened shell; Android and other clients remain frozen for feature expansion.
- Fresh branch builds and their exact scope are recorded below. Production deployment, independent review and real-device validation are still outstanding.

## Next execution queue
Use ROADMAP.md and TODO.md as canonical requirements. These are suggested bounded slices, not authorization to skip phase gates. Inspect code and tests before assuming a task is still open.

| Priority | Task | Acceptance |
| --- | --- | --- |
| P0-01 | Reconcile stale project status and establish clean-checkout baseline | Verify main, review recent merges and CI, run supported build/check commands, record actual failures and limitations; no feature rewrite. |
| P0-02 | Server correctness and reconnect/reconciliation evidence | Cover gaps, duplicate replay, revoked devices, permission isolation and interrupted connections; deterministic tests against existing V2 contracts. |
| P0-03 | Permission-first search and pagination | Close remaining global catalog/search pagination gaps, verify stable cursor behavior and no inaccessible results; do not expose contact upload or private search prematurely. |
| P0-04 | Media processing and lifecycle | Implement a scoped quarantine/validation/transcode slice following approved ADR, with quotas, failure cleanup, authorization and regression evidence. |
| P0-05 | Notification infrastructure | Implement or complete provider-independent queue/retry/token lifecycle and content-minimized payload contracts; keep real APNs/FCM/Web Push gated until credentials and measured delivery are available. |
| P0-06 | Operations and recovery | Verify disposable backup/restore, migration and rollback paths; capture reproducible evidence, plan production storage and monitoring through ADRs. |
| P0-07 | Calls evidence | Move applicable local media probes into repeatable CI if feasible; preserve capabilities and cloud-preview labeling; production media capacity, independent review and push ringing remain gated. |
| P1 | iPhone completion after server phase gate | Prioritize durable outbox/cache, nonce-preserving retries, pagination, reconnect/sync.required, attachment binding and file/video flows; then real-device UX, APNs/CallKit and release gates. During server phase only thin contract validation and permitted maintenance. |
| P2 | Remaining clients after iPhone gate | Web/desktop reliability and distribution, Android/iPad/macOS and other platform completion in canonical roadmap order. |

## External blockers and release boundaries
- Production SMS, push provider credentials and delivery evidence; Apple signing/TestFlight and physical-device validation.
- Production hosting, database/storage scale and DR, SFU/TURN capacity and costs; independent security review and targeted pentest.
- Private E2EE and production calls require their own gates and independent review. Public passkey UX remains gated.
- Do not claim completion based on green historical tests, disabled controls or simulated providers. Never commit secrets; do not deploy production without explicit authorization.

## Session log
### 2026-12-17 — codex/server-baseline-replay from 599c20d · preview validation
- [Apple CI at 4a018a3](https://github.com/Flenym/Luxora/actions/runs/50058384158) completed in 36m57s. Package, simulator compilation and all 8 selected simulator UI tests passed, including profile actions, contact search and accessibility. The initial Intel job exceeded 25 minutes during compilation. Increased only the manual Intel UI job budget to 50 minutes, preserving the selected suite and individual XCTest timeouts. No Apple source changes since IPA `ffb750a`.
- Next verification requires external access. The release origin still returned 503 at the end of the run. Validate the isolated endpoint and provider webhook before a signed two-device call. Keep APNs/CallKit and physical-device media tests open. Next local server work is the provider-independent notification job design and lifecycle tests, subject to the storage ADR.
- `9d6c8ca` added `node scripts/qa-api-disposable.mjs` to the Node verification job. Local Windows and [Linux Node 22 CI](https://github.com/Flenym/Luxora/actions/runs/50058697270) passed all 46 live API smoke scenarios, zero skips, alongside 769 API tests. The smoke suite verifies disabled-media signaling separately from the two-browser SFU check. Temporary state and credentials were removed after the local run.
- Latest Apple source `ffb750a`. [IPA](https://github.com/Flenym/Luxora/actions/runs/50053661262) and [simulator compilation](https://github.com/Flenym/Luxora/actions/runs/50053448739/job/154305656179) succeeded on the Intel fallback. [Swift package](https://github.com/Flenym/Luxora/actions/runs/50053448739/job/154305656924) passed 456 XCTest cases with 6 additional skips, plus all 20 Swift Testing cases. Downloaded via `gh run download 50053661262 -n LuxoraMobile-unsigned-ipa -D data/ipa/ffb750a`. ZIP CRCs valid, iPhone ARM64, minimum iOS 18, LiveKit frameworks and camera/microphone purpose strings present. SHA-256 `e9f0f56f88c01ad3d885aa44e560780717115c2963605d1b52032d0e6c39238a` matches the workflow. Unsigned, no provisioning profile.
- `084a148` resolves two moderate production dependency findings via `npm --prefix services/api update @fastify/static --package-lock-only --no-audit --no-fund --ignore-scripts`. Verified the Swagger UI, local assets and CSP in `operations.integration` (3/3). The restarted loopback API returned 200 for readiness, capabilities, docs, CSS and JS. `npm --prefix <dir> audit --omit=dev` reported zero for services/api, apps/web, apps/admin, apps/desktop and tools/web-e2e. This does not resolve or assess all default-branch Dependabot alerts.
- [Node CI at 084a148](https://github.com/Flenym/Luxora/actions/runs/50054304656) passed 104 protocol, 70 passkey, 23 call-control, 769 API and 49 web tests, 18/18 browser checks, nine axe states with zero violations, decline without capture, two-way media, messages, pins, reactions, offline profile retry and desktop smoke. [Security CI](https://github.com/Flenym/Luxora/actions/runs/50054310895) passed filesystem/image and CodeQL jobs. PR dependency review did not run.
- P0-07. `ffb750a` separates group host confirmation from guest leave. `5ab72aa` tests three-party signaling over HTTP including 403/409. `ea490ef` checks both iPhone formats through recipient download, duplicate send, deletion and cleanup on rejection. Windows `npm --prefix services/api test -- calls-signaling` passed 12 tests, `npm --prefix services/api test -- media.integration` passed 11, and API typecheck passed. Three-device media is unverified.
- [Node, Web and Desktop at 48e0a6b](https://github.com/Flenym/Luxora/actions/runs/50052184171) passed including 18 browser checks, accessibility audit, media probe, pin, reaction and offline profile retry. [Security and container at a6e4f0e](https://github.com/Flenym/Luxora/actions/runs/50052498047) passed filesystem/image checks and CodeQL. The PR-only dependency review was skipped.
- GitHub reported arm64 capacity exhaustion on [the earlier simulator job](https://github.com/Flenym/Luxora/actions/runs/50049960782). `a4d2c06` adds optional `-f intel=true` to manual Apple workflows on macOS 26, with identical XcodeGen, iOS targets and test selections.
- P0-03 and P0-04. `5a2acaa` reuses message and file search cursors after membership removal and with another account. `9232aec` fixes detected M4A voice uploads and tests M4A and MOV access, invalid kind and byte round trips. Windows `npm --prefix services/api test -- search media.integration authorization-matrix` passed 26 tests. Transcoding and quarantine need a separate approved ADR.
- P0-05. `35f3ebf` fixes HTTP 500 after a concurrent session revocation during APNs registration. The regression failed before the fix and returned 401 afterwards without transferring the token. `npm --prefix services/api test -- push-notification` passed 5/5, API typecheck and build passed. No provider delivery claim.
- P0-07. `11c815a` refreshed the SFU pin after Trivy findings. [Security and container](https://github.com/Flenym/Luxora/actions/runs/50003415962) passed. [Node 22 CI at 78d7b0b](https://github.com/Flenym/Luxora/actions/runs/50051513994) passed protocol 104, passkeys 70, call-control 23, API 767, web 49, browser and desktop jobs. The Docker browser test uses synthetic Chrome input with actual LiveKit, TURN infrastructure and signed webhooks. It does not prove external relay traversal.
- `74bfa69`, `e9624d1`, `f4aed08`, `48e0a6b`. Windows `npm --prefix apps/web test` passed 49/49 and `npm --prefix apps/web run build` passed with chunk-size warnings. `npm --prefix tools/web-e2e run test:calls` passed decline before capture, two-way audio/video playback, mute, hangup across 409, release of tracks, message/reaction, API pin/unpin in both clients and offline profile edit/retry. Before the fix a failed PATCH showed saved. Reviewed screenshots under tools/web-e2e/artifacts/calls. See [harness commands](infra/calls/README.md).
- iPhone preview. `b7d0d24`, `34fcf7b`, `958c6a4` cover password-only onboarding, explicit camera and audio controls, video circles and captionless media. [Apple Swift](https://github.com/Flenym/Luxora/actions/runs/50003209021) passed. [Unsigned IPA at 11c815a](https://github.com/Flenym/Luxora/actions/runs/50003537741) downloaded and verified against CI SHA-256 `0185763da53a76b752a771efd12b04143dd59d27e51ee4208b314333faa95507`. `c007e35` stops capture on hangup and retries a newer live revision. [Swift package](https://github.com/Flenym/Luxora/actions/runs/50049960782/job/154293578601) passed 459 XCTest cases including six skips, plus 20 Swift Testing cases. `a6e4f0e` scopes voice playback to the authenticated cache and adds pause/resume, retry and cancellation.
- `5224bf2`. `pwsh -NoProfile -File scripts/start-iphone-preview.ps1 -WithMedia` verified loopback 2222, password enabled, phone disabled, calls configured. A duplicate launch refused to replace the listener. CloudPub startup was blocked by automatic approval policy. The public capabilities URL returned 503. Check HTTPS/WSS, managed ICE and webhook delivery before device QA. No production deployment, signing, APNs delivery or physical iPhone test.

### 2026-12-17 — Web accessibility maintenance
- Chrome screenshot 15 exposed a clipped image download action at 390 × 844. New geometry test failed before the CSS fix (17/18), then passed. `npm --prefix apps/web run build` and `npm --prefix tools/web-e2e test` passed on Node 22.23.2 and 24.16.0 (18/18, zero axe findings across nine states). `npm --prefix apps/web test` passed 49/49 on Node 24. Vite still warns about Hero3D and LiveKit chunks above 500 kB. Screenshots remain local under tools/web-e2e/artifacts/screenshots.

### 2026-12-17 — P0-03 · member title search
- Final Node 22.23.2 run after both search fixes: `npm --prefix services/api run typecheck`, `npm --prefix services/api run build`, `npm --prefix services/api test -- search sync-reconciliation authorization-matrix identity-access` (33/33) and `npm --prefix tools/web-e2e test` (18/18) passed. Full API suite was run on the baseline only.
- Reproduced missing Cyrillic title and display-name results. Both searches now use NFC + lowercase literal substring matching. Regression covers decomposed Ё, a literal underscore, nonmembers and removal between pages. Known-user search selects accepted peers using both relationship indexes and rechecks blocks on cursor reuse. Tested equal display names with distinct usernames. No new public catalog or contact upload.
- Next P0-03 slice: check message and file search continuations after access loss, including snippet redaction. Public-space visibility, ranking and large-list performance remain open.

### 2026-12-17 — P0-02 · V2 replay
- Added a real WebSocket disconnect after applying one dispatch. Replayed both stale and persisted cursors across another account's events and checked ordered IDs, resume position, private trailing gap, checkpoint and HTTP history. Existing tests also cover revoked sessions and authorization changes. This exercises interrupted client application, not packet loss emulation.
- After the API edits on Node 22.23.2, `npm --prefix services/api run typecheck`, `npm --prefix services/api run build` and `npm --prefix services/api test -- search sync-reconciliation authorization-matrix` passed (29 tests in four files). Full 759-test result below is the original baseline.

### 2026-12-17 — P0-06 · local preview only
- Ran `bash infra/operations/test-backup-restore.sh` from a Git archive in disposable Alpine 3.24.3 with bash, sqlite, coreutils, findutils and full lsof 4.99.6. BusyBox lsof was incompatible. With full lsof the new open-reader test reproduced an unsafe success when WAL/SHM were absent. Fixed the pipeline status handling. Drill passed including reader rejection, integrity of nine files, byte comparison, overwrite, symlink and tamper rejection. Production restore, migration and rollback remain open.

### 2026-12-17 — P0-01 · Windows, clean local clone of 599c20d
- [Security and container](https://github.com/Flenym/Luxora/actions/runs/49848561674/job/153601197506) failed at calls smoke on main. CodeQL passed. Only this workflow ran on the docs push. coturn 4.19.2-r0 dropped `--no-dtls`. Commit 68c7485 uses `--dtls=false` and checks CLI support during image build. Remote CI on this branch remains unrun.
- Node 22.23.2, npm 11.13.0. For each of packages/{protocol,passkey-domain,call-control}, services/api, apps/{web,desktop} and tools/web-e2e ran `npm --prefix <dir> ci --prefer-offline --no-audit --no-fund --fetch-retries=1`. All installed. `npm --prefix <dir> run build` and `run typecheck` passed (desktop uses `run compile`, E2E is test-only). `npm --prefix <dir> run test` passed for protocol 104, passkeys 70, calls 23, API 759 across 104 files, web 49 and Chrome 17/17. Desktop Windows smoke with LUXORA_DESKTOP_SMOKE=1 and `node_modules/.bin/electron.cmd .` passed in apps/desktop in the original checkout (Node 24.16.0).
- Git Bash ran the Makefile check-truth recipe directly (no make). Exact release checks initially failed on CRLF, passed after 1e4cd1b. Both Compose config recipes and `bash infra/validate-compose.sh` passed. Docker Desktop built the relay, then Compose hit a temporary Windows metadata file lock. Retrying `bash infra/calls/smoke.sh` passed health, metrics and TURN credential accept/reject. No media quality claim. Xcode/iOS unavailable on Windows.

### 2026-12-16 — agent handoff
- Added repository-level AGENTS.md with bounded autonomous work, architecture and test rules.
- Added this concise queue rather than replacing existing ROADMAP.md and ARCHITECTURE.md.
- Next: P0-01, then first verified unblocked server slice.
- Actual build/tests: not run in this review; historical GitHub Actions status checked.

### Template for the next session
- Date / branch / base SHA / task ID:
- What changed (files and behavior):
- Tests (exact commands, results, environment, links):
- Remaining risks or external blockers:
- Next unblocked task:
