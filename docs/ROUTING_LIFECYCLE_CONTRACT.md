# JAGA v0.6 | Routing & lifecycle internal contract
Status: approved product direction, **proposed implementation contract** requiring Iqbal/Satria/Farros review. Not upstream MAGMA API documentation. Compatible extension to current v0.5 M1 branches; do not edit in-flight PR schema, rename existing endpoints, or change JAGA2 until reviewed. Existing FR01–31, auth/lease/visibility and error envelope continue to apply. New FR32–41; WBS 2.19–2.22 / 3.17–3.21. See FLOWCHART and TEST_PLAN.

## 1. Scope, namespace and architecture
A directed, small local graph of approved evacuation corridors; offline last-known snapshots, not unrestricted navigation. Backend Rust `petgraph` Dijkstra, PostgreSQL; Flutter `flutter_map` polylines and `geolocator` optional one-shot. Exact package versions/license after spike. No AI prediction, no background location, no GPS retention, no route to a closed/unknown/unsuitable site, no navigation outside graph. All competition geometry synthetic; real corridors need independently verified source, permission, authority/SOP and constraints (G21–24). User selects destination and confirms accessible start node; nearest node across obstruction must not be assumed reachable.

Data namespace `(data_mode, community_id, mode)` with data_mode = fixture/live and mode = operational/drill. Live and fixture DB physically separate, no automatic fallback. Public sanitized read-only projection may expose explicitly authorized published graph/road conditions; private observations/grants never public. Server derives community/scope and actual role; user-provided identifiers are not trusted. Only demo fixture graph may be published before official authorization; permanent SIMULASI badge. Preparedness/recovery can overlap response; lifecycle not a replacement for operation status. Public data visibility must be explicitly approved; guest cannot mutate. No precise resident location stored.

## 2. Data model proposal
Reuse existing `communities`, `sites`, `operations`, `residents`, `help_requests`, `tasks`, audit/change sequence, durable inbox and sessions. Migration only after reviewing actual schema. All new FK composite by scope and mode; `version` BIGINT positive; constraints `length_m > 0`, valid WGS84 coordinates, no cross-mode references, timestamps UTC, source and authority references immutable history. Use UUID opaque identifiers. Geography JSON/ordered arrays, no PostGIS initially. IDs never from external text unchecked.

| Entity | Minimum fields | Constraints / notes |
|---|---|---|
| `routing_graphs` | id, community, mode, graph_version, status DRAFT/PUBLISHED/RETIRED, source_ref, license_ref, approved_by/at, valid_until | one published graph per scope, immutable version, authority publication; geometry/profiles validated before publish |
| `road_nodes` | graph_id, id, lat/lon, label, kind, optional site_id, source_ref | coordinates verified for real; node may be manual start only; no user home pin |
| `road_segments` | graph_id, id, from_node, to_node, geometry, length_m, direction, travel_profiles, corridor_ref, source_ref, verified_at | directed edges, reverse explicit edge; endpoints align, no self-loop unless documented, nonnegative finite weight; eligible only approved graph |
| `evacuation_corridors` | id, graph_id, authority_ref, allowed site_ids/profiles, approved_at, review_due | restrict edge set and destination; not hazard proof |
| `road_reports` | idempotency/report_id, graph_id, segment_id nullable, proposed pin optional, category, direction/profile, observed_at, received_at, reporter/grant, evidence note, state PENDING/VERIFIED/REJECTED, version | immutable original report, correction via linked review; unknown pin no direct closure; exact reporter identity private; no photo P0 |
| `road_restrictions` | id, graph_id, segment_id, scope of direction/profile, state CLOSED/LIMITED/UNKNOWN/OPEN_REVIEWED, effective_from, review_due, source report/ref, reviewer, reason, version | OPEN_REVIEWED needs affirmative recent evidence; expiry is UNKNOWN, not OPEN; no conflicting live restrictions without explicit merge/review |
| `road_status_history` | id, restriction_id, version, old/new state, actor, evidence_ref, timestamp | append-only, or existing audit ledger with equivalent fidelity |
| `routing_revisions` | namespace, routing_revision, graph_version, changed_at | monotonic commit-ordered; change if restriction, credible hold, graph or destination eligibility changes |
| `recovery_cases` | id, source_operation_id, original_help_id nullable, subject kind+id, category, status, assignee, next_review, version, authority/evidence refs | unique carry-over for original help, scoped to subject; no silent copy/mode crossover; operation CLOSED allowed |
| `recovery_case_history` | case_id, action, old/new version/state, actor/time, reason/evidence | append-only; no automatic resolution |
| `operation_evaluations` | operation_id, snapshot_version, as_of, aggregate metrics, reviewer, notes | one versioned summary, no person identifiers in public export; derive from authoritative data not manual counts |

Site readiness uses existing `sites/site_status_history/site_facilities`; no assumed capacity or automatic relocation. If graph lacks trustworthy geometry/authorization, show list and no route. On graph revision change old road reports retain historical graph edge identity; remap only with explicit review, not by name. Road reports may be outside active operation as preparedness/recovery, no automatic operation state change.

## 3. Routing eligibility and state semantics
- `PUBLISHED` graph and corridor with valid authority/source/allowed destination. A graph can have zero eligible paths. Graph and restrictions must be current and consistent; if unknown/freshness not verified, fail closed for guidance. Use graph node selected by user; no route to unconfirmed access node.
- `AVAILABLE`: every edge belongs to approved corridor, direction and mobility/vehicle profile supported, road status verified eligible within review window, no effective closure/unsupported limited restriction/credible pending hazard hold, destination eligible. This label means data-defined route available, never safe. `LIMITED` only usable for explicitly permitted profile, unknown restriction excludes.
- Pending road reports are observations. A scoped reviewer may designate a credible temporary hold affecting eligibility while awaiting official decision; record reason/time/expiry review; not public official CLOSED. A report alone does not make an edge verified open or closed. Multiple pending reports/duplicates remain independently reviewed; rejection removes hold only after verifying no other unresolved hold.
- `CLOSED`/`UNKNOWN`/expired: exclude. `OPEN_REVIEWED` requires new evidence and review; never automatically reopen on expiry. On review due, transaction or query-time eligibility checks expire into UNKNOWN and bump revision/invalidation consistently; no stale path remains current even if scheduler delayed.
- Dijkstra min `length_m` (integer positive) on directed edges; stable tie break edge ID or deterministic graph order. Profile constraints hard filter, no unsafe penalty allowing closed edge. Return ordered geometry joined exactly along path; use stable node/edge IDs, cumulative distances, no route if disconnected. No ETA guarantee. No current route shown offline unless server data explicitly verified current, which offline cannot guarantee; cached polyline labeled last-known, no instruction to follow.
- Use consistent read snapshot under transaction; include `graph_version`, `routing_revision`, `computed_at`, `valid_until`, `source_ref`, `mode`, `data_mode`. Before display compare latest known revision, invalidate on mismatch or expiry, request fresh route. Recompute only after origin reconfirmation if user moved, never live track. Do not log exact origin or personal journey history. Rate limit query, bounded graph size/response/path, no upstream call per route.

## 4. Proposed internal REST endpoints
Existing `/api/v1` envelope and AppError; these are *proposed internal* endpoints, not implemented yet. Add schema to actual `contracts/openapi.yaml` by reviewed PR. `Idempotency-Key` UUID for writes; same key+same body returns original receipt, different body → 409; authorization rechecked before returning private receipt. Mutations use `expected_version` where resource exists; no direct status editing from public client.

| Method and path (prefix `/api/v1`) | Scope | Request → response |
|---|---|---|
| GET `/public/corridors` | public sanitized graph if published | community public alias, mode public operational only; graph_version/revision, source, site refs, valid_until, eligibility summary |
| GET `/public/roads` | public sanitized | graph_version, revision, optional cursor; road segment geometry and effective restriction/status, as-of, review_due, no reporter PII |
| POST `/public/routes/calculate` | public read-only compute, rate limited | community alias, graph_version, routing_revision, start_node_id, destination_site_id, profile → RouteResult; no GPS, no persistent route creation |
| GET `/routing/snapshot` | scoped auth (drill/private) | same sanitized fields + permitted operational overlays; no cross-namespace reads |
| POST `/road-reports` | auth resident/relawan scoped | report_id, graph_version, segment_id or proposed pin, category, observed_at, profile/direction optional, note → observation PENDING receipt |
| GET `/road-reports/pending` | reviewer grant | scoped cursor/status, private evidence and current version; redact outside grant |
| POST `/road-reports/{id}/verify` | `review_road_access` grant proposed | decision, expected_version, expected_routing_revision, source_ref, reason, review_due, restriction scope → reviewed receipt/revision |
| POST `/road-restrictions/{id}/reopen` | same scoped grant | new evidence_ref, expected_version, reason, review_due → new reviewed status; no TTL reopen |
| GET `/recovery/cases` | scoped role | filter/source op/status + cursor → case projection |
| POST `/recovery/cases` | authorized coordinator | idempotency, original_help_id/subject/source_op/category → case or existing linked case |
| POST `/recovery/cases/{id}/actions` | assigned/granted role | assign/resolve/reopen, expected_version, evidence, reason, next_review → receipt |
| GET `/operations/{id}/evaluation` | coordinator, external anonymized export separately | consistent versioned aggregate snapshot, as_of, denominator, needs separate |

Public endpoints never expose private RT/roster. Authenticated drill uses scoped endpoints or server namespace, never public operational route mutation. Proposed new capability `review_road_access` requires schema/role grant agreement, no free grant. Coordinator RT review only granted area; cross-area segment needs desa authority. Reporter cannot self-approve by default; exception only under explicit verified SOP and audit, not P0.

Public projection hardening (implemented in `api/routing.rs`): `/public/roads` and
`/public/routes/calculate` accept only `mode=operational` (anonymous `drill` is `422`). Nodes bound
to a `sites.public_visible = FALSE` row are removed from the public snapshot along with every
segment touching them, so labels, coordinates, and geometry cannot reveal a hidden location. Route
requests reject start nodes with `manual_start_allowed = FALSE` as `OUTSIDE_COVERAGE`. Road-report
verification authority is desa-wide only: `coordinator` with `area_id IS NULL` implicitly, others
need an unscoped `verify_road_report` grant; area/site/operation-scoped grants fail closed until a
segment→area mapping exists. `OPEN_REVIEWED` requires `review_due` (verify rejects it with `422`
otherwise) and a NULL `review_due` is read as `UNKNOWN`, never clean.

### Example request (fixture only)
```json
{"community":"sim-desa","graph_version":1,"routing_revision":1,"start_node_id":"sim-A","destination_site_id":"sim-D","profile":"WALK"}
```
Example uses human-readable aliases for illustration; implement actual UUID IDs after schema review.
```json
{"data":{"status":"AVAILABLE","edge_ids":["sim-AB","sim-BD"],"distance_m":500,"graph_version":1,"routing_revision":1,"computed_at":"2026-12-10T12:00:00Z","valid_until":"2026-12-10T12:15:00Z","source":"SIMULASI","is_safety_guarantee":false},"meta":{"request_id":"sim-request","server_time":"2026-12-10T12:00:00Z","mode":"fixture"}}
```
Geometry omitted in this illustrative JSON; actual AVAILABLE result requires validated polyline or ordered coordinates and explicit phase/mode in response. Proposed statuses `AVAILABLE`, `NO_ROUTE`, `OUTSIDE_COVERAGE`, `STALE_GRAPH`, `DESTINATION_UNAVAILABLE`, `REVIEW_REQUIRED`. A valid no-route result is not server failure (200 with status/reason). 401/403 auth/scope; 409 revision/version/idempotency mismatch; 422 validation; 429 rate limit; 503 unavailable; same existing request_id and sanitized user message. No false success.

## 5. Atomicity, sync, offline and security
1. Road report insert is observation only. Verify locks relevant graph/segment/restriction (stable lock order), validate grant and latest versions, record decision/new restriction and immutable audit, increment routing revision on eligibility change, insert durable inbox/change in same DB transaction. After commit emit generic SSE wake. Rejected report must not silently erase evidence or remaining holds. Graph publication/site closure/expiry follow same revision rule.
2. Mobile foreground receives wake, pulls scoped/authorized public snapshot (or polls own backend), compares route revision/affected edge/destination, immediately marks previous path invalid before recalculation. If connection lost, last-known only. Cache separate data-mode, community, operational/drill; private drafts/outbox per account. Re-auth before submit; retain original observation timestamp and draft UUID, display pending until server receipt. Retry with same idempotency key; no silent automatic submission from expired/uncertain lease. Store only needed road location, not reporter GPS trail or home; public report redacts reporter identity and evidence note.
3. Existing JAGA2 signed body/QR types unchanged. Road/recovery write P0 online REST; offline draft optional if tested. Adding signed ROAD_REPORTED or RECOVERY_OBSERVED requires separate proposal schema/version decision, cross-language golden tests, capability/lease and original actor validation; do not encode unknown types into existing QR. Existing offline arrival remains supported per TDD. Avoid fake 'synced' labels.
4. Recovery case creation links original unresolved help, idempotent carry-over and assignment. Close operation and case creation transactional or deterministic retry/unique linkage; assistance remains OPEN/ASSIGNED until explicit evidence resolves, not copied as second active need metric. Reuse case/history or link existing task. Operation closure does not imply return. Return authority reference separate from physical observation; use existing verified return event with correct evidence, version and grant. Keep outstanding needs visible even if operation closed. No health diagnosis, house damage/eligibility claim. Evaluation from snapshot, scope, denominators, as-of; suppress small cells externally.

## 6. Deterministic synthetic graph acceptance
Directed edges A→B 200m, B→D 300m, A→C 400m, C→D 400m. D is approved Posko Simulasi A. No real coordinates until fixture geometry created and labeled. r1 route A-B-D 500m. r2 verified closure B-D excludes it; A-C-D 800m. r3 close C-D → NO_ROUTE. Reject mismatched profile/site/graph, wrong namespace, unsupported direction, stale result. On expired closure no reopening; verified reopening with evidence restores eligibility. Simulated distances only. No route instruction to real location. Test T35–47; all pending.

## 7. Handoff and gates
Iqbal reviews migration and OpenAPI, updates actual contracts only in separate PR; Satria implements repository/state/cache/GPS and tests with agreed DTO, Farros consumes typed state not duplicated fixture repository. Maintain M1 PR scope. G21 graph source/licensing/authority, G22 concurrency/routing/no-route/expiry, G23 recovery/return/scope/summary, G24 real device, resource benchmark and license checks. Existing MAGMA G01/G06, privacy and SOP unchanged. No routing live until gates pass and approved corridor is published. No API integration verified by this document.
