# JAGA v0.6 — Review resolution & traceability
10 Dec 2026. Resolution here means addressed in the specification, not fixed/tested in code. Every P0 must have evidence; pending external gates remain pending. No production or competition outcome guarantee. ID B01–B29 preserved from audit.

| ID | Risk / design decision | FR / WBS / test |
|---|---|---|
| B01 | Internet lost before operation: authorized provisional journal, paper fallback, reviewed mapping; no auto-open/metrics | FR27; 3.11–13; T18 |
| B02 | Independent evacuation: report elsewhere vs actual officer/approved verification, checkout not arrival | FR22–23; 2.13/2.15; T13 |
| B03 | Roster quality: source, last verified, unknown, duplicate review, active snapshot immutable | FR15/18/29; 2.12/2.14; T08 |
| B04 | Conflicting observations: both preserved, disputed count, no LWW, audited correction | FR22–23; 3.11/3.13; T14 |
| B05 | Unknown/unmet need without owner: follow-up case, PIC and review, no automatic hazardous search | FR14/28; 3.02/3.13; T16 |
| B06 | New official recommendations while op active: version review, cycle supersede only, op/needs persist | FR03/04/13; 2.02; T05 |
| B07 | Posko congestion: cached search, explicit each observed person, partial receipts, no admission gate | FR29; 2.15/3.12; T12 |
| B08 | Shift/device loss: pending manifest, incoming acknowledgment, revoke/reprovision; paper and no recovery guarantee | FR29; 3.04/3.15–16; T20 |
| B09 | Site full/closed: status and nullable capacity/facilities, warning, invalidation of affected route, no automatic relocation or transfer | FR20/29; 2.13/3.14; T15 |
| B10 | Cross RT/posko: explicit grants and scoped bootstrap, no full roster/health visibility | FR01/15/22; 2.01/3.10; T02 |
| B11 | Government standards/CSV: mapping and approval pending, aggregate export P1, duplicate preview | FR25/31; 4.06/4.10; T29 |
| B12 | Upstream credential expiry/maintenance: disabled scheduler, approved retention, source/lisensi/handover gate | FR02; 1.06/4.03; T04/T30 |
| B13 | Sensitive data/offline device: minimal functional need, protected cache/key, revoke, no PII QR/log/AI | FR01/11/12/26; 3.04/3.10; T02/T19/T25 |
| B14 | Map external dependency: approved tiles and verified points/list fallback; no fabricated location | FR19/20; 2.16/3.14; T10 |
| B15 | Scope/capacity: 199h estimate explicitly not feasible at ordinary hours; critical demonstration path, reestimate and report missed gates; no unilateral scope removal | WBS; 1.01/4.05; T32 |
| B16 | Elderly not automatically dependent: age prompts needs assessment, no inferred urgent | FR26; 2.12/2.14; T23 |
| B17 | Young resident urgent need: reported urgent review regardless age | FR26; 2.12; T23 |
| B18 | Outdated health-related support info: minimum need and assessed_at/source, review, no diagnosis | FR18/26; 2.12; T23 |
| B19 | Multiple vulnerability factors: overlapping reason tags, one person per band, no duplicated denominator | FR26; 2.12/3.01; T24 |
| B20 | Unknown not routine: explicit UNASSESSED and review queue | FR26; 2.14/3.13; T23 |
| B21 | Offline priority change: version+as-of, queued evidence, server recompute, override review | FR26; 3.12; T24 |
| B22 | Wrong override: authorized reason/expiry/audit, review on version change | FR26; 2.12; T24 |
| B23 | Relawan sees only assigned functional support; no medical history or broad roster | FR01/26; 2.01/2.12; T25 |
| B24 | Assignment not actual resolution: separate need, case, task, whereabouts | FR08/26/28; 2.03/3.02; T16 |
| B25 | Vulnerable locations disclosed: no personal map points, authorized aggregate, suppression | FR19/20/25; 3.01/3.14; T25 |
| B26 | Capacity not accessibility: facilities nullable and operator verified, no automated selection | FR20/29; 2.13/3.14; T15 |
| B27 | Separated families: authorized household scope/mediated reunion P1, no public directory, child privacy | FR25/31; 4.06/4.10 conditional; T29 |
| B28 | Priority confused with triage: transparent operational bands, approved SOP gate and human review; no risk score | FR26; 2.12/2.14; T23 |
| B29 | Marker misleading offline: source/freshness/legend, separate hazard/coverage, list alternative | FR19/20; 2.16/3.14; T10/T11 |

Additional approved requirements: auth first-change and account lifecycle (T01–03); realtime foreground SSE + durable inbox (T26–27); conditional background push (T28); shared VPS and isolation (T31); collaborative PR and mandatory rereview (T32). API contract unverified from Postman; no guessed endpoint. Production SOP/privacy/source and VPS capacity not validated. Record actual tests and decisions in WBS/DECISIONS, do not change status without evidence.

## B30–B41 from v0.6 review (design mitigations, implementation pending)
| ID | Risk | Mitigation / trace |
|---|---|---|
| B30 | False road report | separate observation/restriction, review grant+audit; FR34–35 T37–38 |
| B31 | GPS error / unsafe snap | manual verified node, no fake connector; FR33 T36 |
| B32 | Expiry treated as road open | UNKNOWN/review, explicit reopen; FR35 T39 |
| B33 | Shortest path through unsafe or unapproved area | approved graph, restrictions and unknown excluded, no safe claim; FR32/36 T35 |
| B34 | All alternatives blocked | NO_ROUTE and official guidance; FR36 T39 |
| B35 | Site closed/limited/unavailable | invalidate target; no automatic relocation; FR36 T35/40 |
| B36 | Offline stale graph or closure | last-known only, no current route; FR37 T41 |
| B37 | Route incompatible with mobility/vehicle | explicit profile, unknown restrictions no route; FR33 T35 |
| B38 | Premature return | official reference and existing observation; FR40 T43 |
| B39 | Unresolved aid lost on closure | carry-over linked recovery case, PIC; FR40 T43–44 |
| B40 | Drill/fixture leaks | independent namespace keys and scoped cache; FR39 T42 |
| B41 | Change during journey | version compare, durable pull/SSE invalidation; FR36–37 T40–41 |
Existing B01–29 retained. B09 now invalidates route/destination but still forbids automatic relocation or transfer. Mitigations specified, not claimed implemented.
