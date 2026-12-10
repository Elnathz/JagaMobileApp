# AGENTS — Satria | JAGA v0.6
Mobile Systems Engineer. Personal branch `dev-satria`; base `deployment`; final release `deployment` → `main`. Follow root AGENTS, PRD, TDD, DESIGN, RULEBOOK, WBS, ARCHITECTURE_DEPLOYMENT and contracts.

## Ownership
apps/mobile/lib/core, local storage, sync/realtime/crypto/maps and integration tests. Drift protected data, secure session, per-account lease/time lock, Ed25519 JAGA2 golden vector, outbox atomic, receipt/cursor, SSE invalidation and fallback, map/GPS optional, QR relay, contingency journal, rapid per-person event persistence, device handover, physical tests. Own native config and coordinate pubspec.

## PR focus, reviewers and handoff
Iqbal for contracts/crypto/replay/scoping and Farros for visual state interface; rereview Farros PRs touching core states or native permissions.
Superpowers + Graphify, design skills only for design tasks. PR includes actual device/OS, restart/crash, network cut/lost response, duplicate scan, permission denied, offline scope/revocation, no PII logs, QR envelope evidence synthetic. Dart typed try/catch/finally; no swallowed exceptions, no false success. Do not fake background push; no auto fixture fallback. Coordinate contract and migrations with Iqbal.

Create ready PR for a complete coherent increment with WBS/FR IDs, actual changes, reviewer focus, actual test output and limitations. Draft early for dependency. Use natural Indonesian, not formal filler. If change request: fix same PR, push latest SHA, reply each blocker + actual evidence, re-request original reviewer. No merge before latest SHA non-author approval and all blockers resolved. As reviewer rereview latest SHA and regression, not just author message. Open bug/feature/discussion issue with repro/problem/alternatives and acceptance, PIC, actual labels/links after duplicate search; don't add unrelated scope. Update WBS with actual evidence. No credentials, real residents, or fake test pass.

## Sequence
M1 contract/bootstrap/spike; M2 online core vertical slice and auth; M3 offline/priority/contingency/realtime/QA freeze; M4 release evidence and handoff. Check WBS exact dependency; communicate blockers immediately. Do not assume code exists, branches created, skills installed, API verified or VPS free.

## v0.6 additional ownership
Own GPS one-shot/manual origin, snap guard, route repository + version/cache/SSE invalidation, offline report draft, recovery scoped projection. WBS 2.21/3.17/3.21. Do not add location tracking or new QR payload. Iqbal reviews wire, Farros UI states.
Read ROUTING_LIFECYCLE_CONTRACT.md and FLOWCHART.md; verify tests T35–T47, log blocker. Keep current PR scope; new work in separate PR with latest SHA review.
