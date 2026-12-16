# Luxora — development handoff

Owner: Flenym · Public release: Beta-0.1 · Handoff: 2026-12-16

## Verified repository baseline
- Reviewed main and merge commit be9eb300f9713560bcdc2b78649638501c36cffc (PR #110, engineering completeness). GitHub Actions reported success for Node, Web and Desktop; Apple Swift; Apple IPA; Security and container on that merge commit. See https://github.com/Flenym/Luxora/commit/be9eb300f9713560bcdc2b78649638501c36cffc and repository Actions.
- PROJECT_STATE.md and TODO.md still describe PR #110 as awaiting merge at their historical checkpoint. Do not redo it; reconcile their stale statements against current main and actual CI evidence.
- Historical recorded evidence (not rerun for this handoff): API 759 tests across 104 files, web 49 unit tests and 17/17 browser checks, 8/8 selected iOS simulator UI tests, local calls media 18/18 browser and 14/14 API probe. See PROJECT_STATE.md for scope and limitations.
- Server: Node 22/Fastify, SQLite WAL, Zod protocol, durable realtime V2, auth and device sessions, messaging/community/media foundations. Calls are locally verified with configured LiveKit/TURN, not production-ready or E2EE.
- iPhone: SwiftUI/LuxoraKit, Keychain and API-connected flows; in-memory store and incomplete offline, media, reconciliation and push behavior. Web /app is a developer preview; Electron runs it in a hardened shell; Android and other clients remain frozen for feature expansion.
- This handoff is a repository/documentation review, not a fresh local build, security audit, production deployment or real-device test.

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
