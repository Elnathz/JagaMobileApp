# JAGA v0.5 — WBS snapshot and delivery gates
Live source: https://docs.google.com/spreadsheets/d/141zLbLHAK9PeYVpmWcJ54qzKqVuq12sv4UGdLRddP0Y/edit . In-place revised 10 December 2026; preserve 40 old IDs and add 18. Six tabs Ringkasan, Milestone, WBS, Checklist, Timeline, Kebutuhan dan Gate. 58 tasks, 116 deliverables, 185 P0 hours + 14 P1 hours = 199 estimated person-hours, not results. All statuses initially Belum mulai on readback; status only changes with evidence. Progress weighted by checklist completion; Selesai requires reviewed PR and tests. P0/P1 here backlog, not resident priority. 

| PIC | Tasks | Deliverables | P0 h | P1 h | Total h |
|---|---:|---:|---:|---:|---:|
| Farros | 22 | 44 | 67 | 4 | 71 |
| Iqbal | 20 | 40 | 71 | 5 | 76 |
| Satria | 16 | 32 | 47 | 5 | 52 |
| Total | 58 | 116 | 185 | 14 | 199 |

**Feasibility warning:** 199h in four calendar days = 16.6h per person per day on average even before integration overhead; 185h P0 = 15.4h/person/day. At 8h × 3 × 4 only 96h, and 10 Dec already underway. This is NOT a feasible ordinary-hours commitment. Do not silently remove approved core features, but Farros must decide what is demonstrated/tested, report incomplete scope, and reestimate/parallelize based on real capacity; no all-nighters assumed. Prioritize functioning vertical slice before polish. Target milestone dates not promises. 

| Gate | Target WIB | Demonstration/evidence |
|---|---|---|
| M1 | 10 Dec 21:00 | SDK, Flutter/Rust/DB smoke, schema JAGA2, API mapping gate, design/role branches, VPS preflight |
| M2 | 11 Dec 21:00 | Auth+guest, MAGMA/cache, person roster, needs/priority, op authority+target, per-person arrival, signed direct event/cursor, SSE |
| M3 | 12 Dec 20:00 | Offline/QR relay, contingency, conflict, review, map legends/list, drill/handover and critical security |
| M4 | 13 Dec internal 18–21 | Actual device, audit, backup/restore where relevant, tested APK/source/video/README; official cutoff confirm, release PR/rereview |

## New tasks (existing ID list and per-task dependencies/acceptance in sheet)
| ID | PIC | Target | Task |
|---|---|---|---|
| 1.11 | Iqbal | M1 | Person/operation/priority schema and grants |
| 1.12 | Farros | M1 | Design freeze UI01–50 and prototypes |
| 1.13 | Iqbal | M1 | Shared VPS preflight + DB ADR |
| 2.12 | Iqbal | M2 | Resident registry and priority rules |
| 2.13 | Iqbal | M2 | Operation/site/whereabouts/occupancy |
| 2.14 | Farros | M2 | Individual roster/priority UI |
| 2.15 | Farros | M2 | Operation/rapid check-in UI |
| 2.16 | Satria | M2 | GPS/map core and fallback |
| 2.17 | Iqbal | M2 | Durable inbox/SSE |
| 2.18 | Satria | M2 | SSE lifecycle + notification |
| 3.11 | Iqbal | M3 | Contingency/review/visitor |
| 3.12 | Satria | M3 | Local contingency and individual batch |
| 3.13 | Farros | M3 | Review, follow-up, contingency UI |
| 3.14 | Farros | M3 | Map UI and shelter legend/detail |
| 3.15 | Farros | M3 | Drill/handover/notification UI |
| 3.16 | Iqbal | M3 | Drill isolation/handover grants |
| 4.10 | Iqbal | M4 | Conditional import/export backend |
| 4.11 | Satria | M4 | Conditional push provider |

Critical order (not a replacement for full WBS): M1 contracts → auth/guest/MAGMA report → roster and priority → operation target/authority → signed arrival → durable sync & QR → conflicting evidence + review/contingency → map and SSE → E2E & release. Use stub interface/fixture UI while contracts frozen; never claim stub/live integration. Farros owns acceptance and decides if scope change required, no unilateral removal. P1 conditional; if remote judge needs deployment, HTTPS mandatory. Gate G01 actual API unresolved; G14 privacy/SOP, G15 map source, G16 shared host, G17 contingency, G18 push approval, G19 rereview, G20 government compatibility. Use AGENTS GitHub workflow; update task status/evidence, reference actual WBS ID and FR. Do not put credentials/data warga in tracker.
