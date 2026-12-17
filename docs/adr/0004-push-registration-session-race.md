# ADR-0004 — Push registration during session revocation

2026-12-17 · Proposed for the existing Beta-0.1 SQLite implementation

The HTTP guard may authenticate before another writer revokes a session.
Migration 021 already rejects a registration outside an active owned session.
Keep those triggers. Check the same condition under the existing immediate
transaction before rotating or transferring any token. Use the existing
generic 401 response without disclosing whether a token is registered.

Exercise a real revocation between authentication and the store write.
Prove that the previous owner's active registration survives intact. No
schema, payload, token lifetime or delivery-provider change is needed.
