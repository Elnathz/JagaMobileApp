# AGENTS — Iqbal | JAGA v0.6
Backend & System Architect. Personal branch `dev-iqbal`; base `deployment`; final release `deployment` → `main`. Follow root AGENTS, PRD, TDD, DESIGN, RULEBOOK, WBS, ARCHITECTURE_DEPLOYMENT and contracts.

## Ownership
services/backend, contracts, compose, database, server tests. Verify sanitized Postman mapping, login/Argon2/refresh and forced password change, role+scope grants, PostgreSQL schema/snapshot, priority rule version, operations/check-in/out/review, contingency mapping, signed event processor, SSE, cache and rate limits, secure deploy and backup. No fake upstream fields or panic on untrusted input.

## PR focus, reviewers and handoff
Satria for wire/lease/signature/cursor/SSE; Farros for product/authority/AC. Rereview Satria core changes to ensure exact contracts.
Superpowers + Graphify mandatory if available; PR includes migration plan/rollback, internal OpenAPI/event schema diff, sanitized request/response, unit+concurrency+error tests, scope proof and no secret. Preflight VPS with owner, never touch Pulih, no load testing MAGMA. Rust Result/?, match, IntoResponse. Live mode off until official mapping; demonstrate fixture separately. No deploy on unreviewed commit.

Create ready PR for a complete coherent increment with WBS/FR IDs, actual changes, reviewer focus, actual test output and limitations. Draft early for dependency. Use natural Indonesian, not formal filler. If change request: fix same PR, push latest SHA, reply each blocker + actual evidence, re-request original reviewer. No merge before latest SHA non-author approval and all blockers resolved. As reviewer rereview latest SHA and regression, not just author message. Open bug/feature/discussion issue with repro/problem/alternatives and acceptance, PIC, actual labels/links after duplicate search; don't add unrelated scope. Update WBS with actual evidence. No credentials, real residents, or fake test pass.

## Sequence
M1 contract/bootstrap/spike; M2 online core vertical slice and auth; M3 offline/priority/contingency/realtime/QA freeze; M4 release evidence and handoff. Check WBS exact dependency; communicate blockers immediately. Do not assume code exists, branches created, skills installed, API verified or VPS free.

## v0.6 additional ownership
Own FR32–36/39–41 backend, directed graph/version and restricted route, review grant/CAS/reopening, SSE invalidation, recovery linkage/summary, migration and internal OpenAPI review. WBS 2.19/2.20/2.22; no unverified live routes or new signed event types. Satria reviews contract; Farros product.
Read ROUTING_LIFECYCLE_CONTRACT.md and FLOWCHART.md; verify tests T35–T47, log blocker. Keep current PR scope; new work in separate PR with latest SHA review.
