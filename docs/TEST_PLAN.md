# JAGA v0.6 — Verification & acceptance plan
10 Dec 2026. All tests PLANNED, none passed by this document. Run fixture-only automated/physical tests on own environment; no scanning or load tests against MAGMA or Pulih. Use synthetic Desa Contoh, 2 RT, 12 households, 24 people, 16 targets, 7 household ack; 10 shelter + 2 assembly + 1 departed + 1 self-reported transit + 2 unknown, 2 help, 3 tasks. Capture SHA, OS/device, mode, date, command, observed vs expected, screenshot/log with no PII, reviewer, WBS. On failure open/reuse issue and rereview PR. 

| ID | Scenario / steps | Expected / evidence | PIC |
|---|---|---|---|
| T01 | Guest cold start online/offline; login invalid, valid temporary password; attempt private API before first change; reset | Public cache only guest; generic 401, forced change gate, verified bootstrap, no role dropdown, reset revokes | Iqbal/Farros/Satria |
| T02 | Try RT A token on RT B roster, forged actor/role, unauthorized site checkin, access another household, export and SSE | 403/404 no data, local purge/epoch; server-side scope, no PII leak | Iqbal/Satria |
| T03 | Concurrent refresh, old refresh reuse, account/device disabled | Single flight rotation, reuse revokes family, stream disconnect, pending retained and reviewed | Iqbal/Satria |
| T04 | Adapter mock login failure/429/timeouts/invalid shape/cache expiration, quota limit, access end | persisted last attempt ≥1h, no retry bypass, stale/partial/unavailable, fixture isolated; mapping live gate pending | Iqbal |
| T05 | same report twice; recommendation changes no level change; A→B→A; delayed old report; open cycle concurrently | proper version, chronology review, one open, new cycle ack resets only info, op/tasks persist | Iqbal/Farros |
| T06 | Broadcast WA/radio, explicit reply, assisted ack, inbox opened, duplicate event | broadcast/unread no ack; one unique household/cycle; source/method visible | All |
| T07 | Request help offline, retry lost response, task outcome no ack | one request, pending vs accepted; outcome not safe nor auto resolve | All |
| T08 | Create person no account, duplicate candidates, missing profile, deactivate after snapshot | roster verified_at/source, no auto merge, no active denominator drift | Iqbal/Farros |
| T09 | Operation open without authority, empty targets, concurrent open; amend target | reject invalid, one op per mode, reason and initial/current denominator audit | Iqbal |
| T10 | Deny GPS; invalid/null coords; tile fails; offline list | manual selection/valid markers/list fallback, source, no fabricated pin or radius | Satria/Farros |
| T11 | Map legend and role views; RT coverage low/high; official status and site closed | distinct symbols/text, no personal locations, no safety meaning; stale label in both themes | Farros |
| T12 | Rapid search household with 4 persons; select only 2 observed, repeat, partial failure; visitor unlisted | each distinct signed event; partial statuses, idempotent; no entry barrier; measure usability actual time | All |
| T13 | Person reports elsewhere, officer verifies approved method, checkout, later transfer/arrival | report separate, checkout not arrival, latest verified timestamp, one active stay and historical arrival separate | Iqbal/Satria |
| T14 | Two devices offline verify same person different sites; sync reversed order and duplicate | both immutable evidence, disputed bucket, no LWW/double count, authorized review correction | All |
| T15 | Unknown capacity, close occupied posko, inaccessible facility, stale status | unknown not 0, closure warning, destination invalidated, no automatic relocation, capacity/time source and visitors separate | Farros/Iqbal |
| T16 | Unknown whereabouts, unmet need assigned, outcome then review, reopen | one active case per reason, PIC, assignment not resolution, no automatic hazardous dispatch | All |
| T17 | Unlisted visitor arrives; duplicate temporary case and match candidate | care not blocked, no auto merge or denominator increase, authorized review/amendment | All |
| T18 | Airplane before operation, valid contingency lease, provisional obs + restart + relay, mapping online; expired lease paper | record durable original hash, no authoritative operation/count until approval; paper provenance | All |
| T19 | Signed JAGA2 cross-language golden vector, tamper/replay/wrong community/expired lease, lost response/restart | exact canonical bytes, no PII, stable original receipt, unknown key review, no silently removed pending | Iqbal/Satria |
| T20 | Handover pending queue and incoming officer, lost device/reprovision, revoke | no key sharing, acknowledged manifest; pending recovery not promised, locked private cache | All |
| T21 | Drill operation while real mode open, fake drill QR to real mode, export/share | strict mode keys, no cross count, banner, no official alarm | All |
| T22 | Bootstrap interrupted, cursor pagination, competing committed events, scope epoch changed | atomic projection/cursor, no skipped seq, rebootstrap retains protected outbox | Iqbal/Satria |
| T23 | Independent older adult, young urgent report, child unsupported, unknown, reviewed routine | transparent bands and reasons, no diagnosis/triage; unknown not routine; authorized human review | Iqbal/Farros |
| T24 | Multiple factors, rule version change while offline, override expiry, task assigned vs resolved | unique per band, stale rule label, server recompute+audit, no duplicate or automatic downgrade | All |
| T25 | Inspect QR/log/public endpoints/exports/map/account cache/AI prompts for personal and medical details | minimal role-scoped projections, no PII in QR/log/guest, small-cell suppression, secure storage verified or no production PII | All |
| T26 | Commit change while foreground SSE open; duplicate hints; measure p95 | one wake->scoped pull, no personal payload, target <=3s connected; measure actual not guarantee | Iqbal/Satria |
| T27 | Stream disconnect/reconnect, missed events, expired token, revoked role, app background/foreground | cursor durable, fallback internal pull, single-flight refresh, no fake live, stream closes on revoke | Iqbal/Satria |
| T28 | Android permission denied, background provider conditional approved, app closed/offline | in-app still usable, generic local only on received data, no guaranteed push, rulebook gate | Satria |
| T29 | Optional CSV invalid/duplicate/out-of-scope, preview commit/rollback, aggregate export/reunification | authorized only, atomic and anonymized, no public search, standards unverified until reviewed | Iqbal/Farros |
| T30 | Dependency and secret audit, source/AI/license, reproducible clean clone, upstream token disabled | actual versions/source/license, no secret in history, documented upstream retention and blocked live | All |
| T31 | Shared VPS authorized preflight, own fixture 10/25/50 users, resource caps, backup/restore; Pulih health check | no unauthorized change, actual thresholds and stop conditions, HTTPS if online; restore isolated | Iqbal/Satria |
| T32 | Final PR latest SHA, original change requests, fixes + regression, rereview; release video and runnable source | independent reviewer, no open blockers, exact tested SHA, deadline confirmed, failed gates disclosed | Farros/All |
| T33 | Light/dark, 320dp/390dp, 200% text, tap targets, screen reader, keyboard, reduced motion | no critical clipping, semantic labels and contrast; actual device screenshots | Farros/Satria |
| T34 | Inject IO exception, SQL rollback, 401/403/409/422/429/503, malformed JSON, map failure | typed error, no false success, pending remains, retry only transient, no stack/secret | All |

Critical demonstration: T04/05/06 → T08/09/23 → T12/13/14/18/19 → T26/27 → T32/33. Other P0 remain target, record unmet acceptance. Measure cold start target <=3s, PSS <=120MB idle, APK per ABI <=25MB, core response <=50KB/page, map storage separately; these are targets, not results. Test actual Android device, conditional iOS only if Mac/SDK verified. On shared host use only approved resource test and stop if Pulih impact. No user data or upstream secrets in evidence.

### Coordinator admin retry (WBS 2.11 / FR04, T34)

`apps/mobile/test/jaga_app_test.dart` covers close-cycle requests with the same normalized reason versus different reasons. A test-only repository models a committed close followed by a lost response: retry with the same key returns the first result without a second effect. This validates the Flutter caller, not HTTP replay. The current backend close handler guards status and expected version but does not replay a receipt by idempotency key, and `HttpJagaRepository.executeAdmin` is not wired.

Admin retry keys live only in the current controller and sign-in. No automatic replay or duplicate-prevention guarantee crosses restart or sign-out. Before enabling live admin retries, reconcile an uncertain result with the current authoritative cycle, operation, or roster state; only submit a new command when that state confirms it is still needed. Persistent pending commands or server-side receipt replay are not accepted as implemented by this fixture test.

## v0.6 regression and acceptance (new tests, not executed)
| ID | Scenario | Required result | Owner |
|---|---|---|---|
| T35 | Directed synthetic graph A–B–D vs A–C–D; wrong direction/profile; closed destination | shortest eligible path only; stable edge list/geometry; reject incompatible destination/profile | Iqbal |
| T36 | GPS denied/inaccurate/off-graph; nearest node across obstruction; map unavailable | manual verified node or no route; no artificial connector, no stored location | Satria/Farros |
| T37 | Duplicate report UUID, mismatched segment/area/mode, unauthorized guest | idempotent receipt, scope+validation reject, no official closure from pending | Iqbal |
| T38 | Report credible pending, false/rejected, conflicting verify with stale version | caution suppresses affected route where applicable; audit, CAS conflict, no false official restriction | Iqbal/Farros |
| T39 | Close B–D and then C–D; restore after review; TTL expires | invalidation→800m alternative then NO_ROUTE; expiry not OPEN; explicit reopen only | All |
| T40 | Route computed during concurrent closure or graph publication | version mismatch rejected/recomputed, old path marked invalid; no stale recommendation | Iqbal/Satria |
| T41 | SSE disconnect, duplicated hint, foreground return, offline/cache restart | durable pull, last-known labels, pending drafts preserved only if implementation verified; no fresh offline claim | Satria |
| T42 | Cross-account/RT/community, drill vs operational, fixture vs live road and recovery | no shared private projection, restriction or counter; no real fixture fallback | All |
| T43 | Operation close while help unresolved, authority return recorded separately | case survives; checkout != return; no automatic resolution or safety claim | Iqbal/Farros |
| T44 | Assign, resolve, reopen recovery case; duplicate/stale version | audit and CAS; scope enforced, reason/evidence; original help linkage retained | Iqbal |
| T45 | Summary mixed statuses, missing denominator, small groups, external export | accurate disjoint counts and independent needs; N/A, as-of, suppression, no PII | All |
| T46 | New UI51–60 in light/dark 320dp/200%, stale/denied/no-route/map/list, simulated fixture | no clipping, accessible icons+text, persistent SIMULASI and authority disclaimer | Farros/Satria |
| T47 | Graph import source/permission, load test only own fixture, package license, real device E2E | source/authority gate or demo synthetic; exact SHA and measured resource/latency, no MAGMA stress | All |
All new tests PENDING at documentation update. Do not treat author reports on existing PRs as evidence for v0.6. Release claim only for tested slices. For live route publication G21/22/23 plus existing privacy/SOP/MAGMA gates; no stale or simulated route as real advice.

Backend automated coverage on the routing/road-report slice (T35–T43) lives in
`services/backend/tests/routing_and_road_reports.rs`; it proves contract behaviour only and does
**not** satisfy the device, UI, SSE-reconnect, or real-world-route parts of those scenarios, which
remain PENDING. Fixtures are SIMULASI and `is_safety_guarantee` is always `false`.
