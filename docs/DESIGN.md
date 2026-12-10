# JAGA v0.6 — DESIGN.md
Open Editorial Civic Utility + Limited Modernist Glass Chrome. D-001 Civic Cobalt visual override from Farros UI PR #3 retained; baseline UI01–50 plus UI01B welcome, new UI51–60 (61 frame IDs, not 61 distinct navigation pages). Normative proposal, not implementation claim. UI in natural Indonesian, no em dash, emoji, decorative filler or real residents in mockups. PRD/TDD define logic, not prototype. Use approved design assets and verified skills.

## 1. Brand and design principles
Civic Cobalt Blue #1E40AF, light canvas #F5F7FB, dark #0F172A. Official team JAGA mark in apps/mobile/assets/branding/jaga_logo_mark.png, Plus Jakarta Sans local. Open editorial spacing, minimal glass bottom nav only with solid fallback, mountain silhouettes/topographic contour accents; no card soup, official government brand, neon or 3D icons. Never use green to mean safe. Neutral medical icon, not protected Red Cross. Persistent SIMULASI, source, as-of, offline/pending/conflict on critical data. No real route implied by schematic illustration.

## 2. D-001 tokens
| Token | Light | Dark |
|---|---|---|
| canvas | #F5F7FB | #0F172A |
| secondary surface | #EEF2F7 | #1E293B |
| elevated/card | #FFFFFF | #1E293B |
| text primary | #111827 | #F8FAFC |
| text secondary | #4B5563 | #CBD5E1 |
| muted | #6B7280 | #94A3B8 |
| hairline | #E2E8F0 | #334155 |
| control border | #CBD5E1 | #475569 |
| primary CTA | #1E40AF | #60A5FA |
| CTA text | #FFFFFF | #0F172A |
| brand tint | #EBF2FF | #1E3A8A |
| success text/tint | #15803D / #ECFDF3 | #86EFAC / #14532D |
| warning text/tint | #A16207 / #FEF9E7 | #FDE047 / #422006 |
| danger text/tint | #B91C1C / #FEF2F2 | #FCA5A5 / #450A0A |
| info text/tint | #1D4ED8 / #EFF6FF | #93C5FD / #1E3A8A |
| neutral text/tint | #4B5563 / #F1F5F9 | #CBD5E1 / #334155 |

Plus Jakarta Sans static TTF 400/500/600/700 (SIL OFL-1.1, actual license check), 32/38 display, 24/30 heading, 18–20/26 section, 15–16/24 body, 14/20 label, 12/18 metadata. 4/8 grid, 20dp margins, 16dp inputs/buttons, 20–24dp focal cards, 28–32dp sheets/nav. Material Symbols Outlined, 48dp targets. 320dp/200% reflow, 120–220ms motion, reduced motion, accessible text contrast. No redesign of existing PR UI unless necessary for product behavior.

## 3. Frames and layout
390×844 reference; 320,360,430dp, landscape optional; 200% font scaling, no truncated status/disclaimer, wrap/reflow single column, scrollable sheet, safe areas, keyboard avoidance. Bottom nav 4 tabs or guest 3, large targets and label; global sync and inbox on auth header; connection hint not proof. Sheet and modal accessible title/focus/escape; screen reader labels status/number/marker; list alternative for maps. Use loading, empty, error/retry, cached stale, partial, offline pending, unauthorized, conflict/review, drill and denied permission variants. No shimmer pretending current data. Offline write shows 'Tersimpan di perangkat · belum diterima server'. On accepted receipt update authoritative view; duplicate no extra count. Critical CTA fixed only if safe area+keyboard+text scale; otherwise scroll. Never require GPS, camera or notifications for access to public info. 

## 4. Navigation
Guest Beranda/Peta/Panduan, login CTA. Warga Beranda/Peta/Keluarga/Profil, help/guide from home. Relawan Tugas/Posko (if granted; otherwise scope list)/QR/Profil, map via tasks; coordinator Ringkasan/Warga/Operasi/Profil, map via ringkasan. RT and desa scope label, no free role switch. Review/roster/shelter permissions derived from session. Inbox/global Sync Center from header. First sign-in temporary password change, bootstrap; expired scope locks private and offers public data/paper SOP. Public map never displays private RT need counts or roster.

## 5. Reusable components and variants
| Component | Anatomy / variants |
|---|---|
| AppShell / AppBar / BottomNav | role/area, header actions, active label, safe area; 3/4 tabs, scope locked |
| PrimaryButton / SecondaryButton / IconButton | default, pressed, loading, disabled, error; 48dp, text with wrap |
| Field / Select / Search / CheckItem | persistent label, hint, inline error, focus, keyboard, multi-select unchecked default |
| Banner / SourceFooter | live/stale/partial/unavailable/fixture/drill; source/time and exact disclaimer; no fake status |
| SyncIndicator / InboxBell / ReceiptRow | offline/pending/relayed/accepted/review/rejected, last contact, unread separate |
| ReportCard / VersionCompare | official raw text, old/new exact field, link, cycle state; no AI interpretation |
| CoverageMetric / CountRow | numerator/denominator and N/A, as-of, independent metric, disjoint status buckets |
| PersonRow / HouseholdCard | authorized minimal identity, RT, status, reason tag; no safe claim |
| PriorityBand / NeedTag | urgent review, assistance, unassessed, followup, routine; reason, rule version, as-of; text + symbol |
| TaskCard / FollowupRow | case, owner, type, due review, outcome separate; no auto dispatch |
| SiteCard / FacilityRow | marker type, source, state, capacity nullable, current observed count, as-of, accessibility nullable |
| MapMarker / LegendSheet / LayerToggle | symbol+label, map/list, selected/unselected, closed, unknown, stale, cluster |
| RapidCheckin / PersonSelection | each individual explicit physical observation, partial success and receipts |
| ConflictCompare / ReviewSheet | both immutable evidence, actor/time/method, last uncontested, expected version and reason |
| ContingencyBanner / JournalRow | provisional and mapped/review, paper fallback, no authority implied |
| QRFrame / ScannerPreview | non-scannable placeholder, permission, tamper/unknown/expired/duplicate, offline relay vs accepted |
| EmptyState / ErrorState / Skeleton | actionable retry/cache/manual selection; no overpromising |
| ConfirmationDialog / HandoverCard | consequences, pending count, current scope, cancel; never erase queue silently |

## 6. Map icon and legend system
| Layer / marker | Icon and color | Semantics |
|---|---|---|
| Gunung api | mountain; official raw level text and source-approved status mapping, unknown gray | distance not risk; no radius |
| Posko | house, teal | open/limited/closed/unknown label; gray x for closed |
| Titik kumpul | group, blue | verified site, not automatic recommendation |
| Fasilitas kesehatan | heart-pulse, info blue/slate | neutral non-protected icon; verified source only |
| Kantor koordinasi | landmark, slate | verified contact/site |
| Lokasi sendiri | locate blue dot | optional one-shot; no tracking |
| Kebutuhan bantuan | hand-heart amber + aggregate count | authorized per-area only |
| RT | neutral/teal sequential + numeric ratio/label | administrative/coverage only, centroid if approved, no fake boundary |
| KRB | official legend when verified and authorized (P1) | distinct hazard layer, version/source; no synthetic polygon as real |

Map UI toolbar search, locate, layer, list, zoom accessible; legend sheet grouped Geologi / Fasilitas / Operasional. Marker tap bottom sheet with source, update time, state, detail; stale label persistent, unknown values explicit. No public personal marker, no name or health; suppress identifying aggregates. Cluster when dense. Basemap unavailable show neutral authorized markers with coordinates or list; source attribution always. Light/dark adapted marker contrast and labels; do not confuse brand cobalt with hazard status. Approved-corridor route detail only, with source, version, disclaimer and no route state (UI51–55). 

## 7. Screen catalog (UI01–UI50 + UI01B welcome)
UI01B Welcome uses existing D-001 onboarding: brand/logo, Masuk and Buka Panduan Publik, persistent simulation state. Frame name `UI-XX / Guest|Warga|Relawan|RT|Desa / Name / Light|Dark / State`. Use component variants, not arbitrary new features. All UI except optional P1 portions per PRD. Each row is visual brief and behavior; TDD authoritative.
| ID / frame | Hierarchy / controls | States and acceptance |
|---|---|---|
| UI01 · Splash | Wordmark JAGA kecil; status bootstrap aktual; CTA retry dan akses publik. | Session/scope checked before private UI; guest can view cached public; no fake progress. |
| UI02 · Masuk / ubah sandi | Username dan sandi dari petugas, CTA Masuk; Lanjut tanpa akun; first-login password-change sheet current/new/confirm; reset melalui koordinator. | No social login, role picker or public signup. Generic 401, offline first login disabled; forced change before private data; no password screenshots. |
| UI03 · Bootstrap & izin | Tiga tahap session, data dan izin perangkat; role/RT/site scope; GPS/notif optional contextual prompts. | No fake progress; failure locks private data, retry guest; permission denial never blocks info. |
| UI04 · Laporan | List of available official report streams/versions; detail shows title, level verbatim or unavailable, timestamps, source footer, full official recommendation if present, version/history selector, official source link if validated. | Search/filter only supported data; refresh to server cache, not direct MAGMA; partial/stale/fixture/none/error variants; no invented official text, no summary presented as official; old version read-only unless explicitly active in a scoped task. |
| UI05 · Panduan | Header, source/verification note, list of verified guides, configured contacts and meeting points with explicit local source; cards with title + short description. | UI12 detail and dialer when number valid; no turn-by-turn navigation/prediction; cached offline and missing package states. Unverified content never becomes emergency advice. |
| UI06 · Sync Center | Global entry: network/probe status, last sync, counts pending/relay/conflict/rejected; Sync now button; event list with filters, expandable reason, short pseudonymous ID and timestamps. | Retry single-flight; no silent discard or manual success override. QR entry according to role; reauth/lock banner; separate receipt and pending pull. Include queue empty, retry, conflict, rejected, expired roster, server unreachable and relay variants. |
| UI07 · Profil & tema | Nama akun minimal, role/scope, theme Light/Dark/System, status perangkat, notifikasi, aksesibilitas, logout. | No role switch; revoke lock, pending warning; no external provider promise. |
| UI08 · Beranda warga | Gunung terkait komunitas dan laporan terbaru, aktif cycle ack terpisah, kebutuhan keluarga, CTA peta/pendampingan/panduan. | Source/freshness; no active cycle, guest no mutation, local pending; family details only authorized. |
| UI09 · Detail dan konfirmasi | Back, report title, official level/time/attribution, exact recommendations, current cycle version label, complete content, persistent ack panel, CTA “Konfirmasi penerimaan informasi”. | Confirmation sheet explains receipt ≠ safe/evacuated; offline local pending, synced confirmed; prior-version label; duplicate no increment; obsolete version saved as history only per TDD; when no active cycle or not eligible, explain disabled. |
| UI10 · Ajukan pendampingan | Pilih anggota yang diotorisasi atau rumah tangga, kategori kebutuhan fungsional, catatan terstruktur; bukan SOS, kontak resmi bila ada. | No diagnoses/medical advice; pending is not received; no duplicate submit. |
| UI11 · Bantuan saya | Status filter/list; request type, date, state and optional carry-over; detail timeline from actual data, “Ajukan pendampingan” when eligible. | UI10 new; opening detail does not resolve; pending separate; cancelled/resolved only from real state, no invented ETA; empty and stale states. |
| UI12 · Detail panduan | Heading, source and reviewed date, full accessible text, local contacts/meeting points if verified, external link when available. | Scroll and text reflow; offline read from approved cached package; no automatic evacuation directions; missing content state with source rather than invented advice. |
| UI13 · Tugas relawan | Queue tugas dengan subject person/household, status, prioritas operasional dan alasan kebutuhan minimal, lokasi site/RT. | Scope assignment; no auto search in hazard; stale, cancelled, pending, reassignment. |
| UI14 · Detail tugas | Subjek, area, grant, kebutuhan fungsional minimum, sumber laporan/operasi, action start/outcome/ack atau observation. | Expected version; no completion=safe; conflict route to review. |
| UI15 · Catat konfirmasi multikanal | Household, versi, channel app/WA reply/telepon/radio reply/visit, metode bukti, actor; explicit receipt. | Broadcast is not acknowledgement; actor original; signed event; offline pending. |
| UI16 · Catat hasil | Task summary, category radio tiles from TDD (DELIVERED, ASSISTED, UNREACHABLE, FOLLOW_UP_REQUIRED as eligible), helper explanation; review and Simpan hasil. | Completion does not mark household safe or auto ACK/resolve. Validate status/version; pending record durable. Follow-up flag visible; coordinator determines next step. No private note in QR. |
| UI17 · Ekspor QR | Eligible own pending event list; event type/short ID/subject pseudonym, label local time; full square QR placeholder, instructions and “Kembali ke antrean”. | QR placeholder cannot be scanned in Figma. Real code generated only from exact signed envelope by implementation. Export does not remove queue, mark sent or claim coordinator received; no eligible, invalid lease, generation failure variants. |
| UI18 · Warga dalam cakupan | Scoped people/household search, needs instruction minimal, case/last observation status. | No global private roster, no diagnosis; revoked/expired locks. |
| UI19 · Ringkasan koordinator | Header RT/desa, cycle coverage 7/12, operation targets 16, shelter 10, assembly 2, departed 1, reported transit 1, unknown 2; unresolved cases/needs, pending separate, map link. | N/A denominator zero, dispute bucket, as-of; no safe percentage; drill banner. |
| UI20 · Kelola siklus | Active version and snapshot denominator; latest report comparison link; list previous cycles, labels and timestamp; open/close actions with consequences. | Online only, explicit confirm; create snapshot atomically; existing cycle/409 refresh; closed history retained; no manual status edit. UI26 for supersede. |
| UI21 · Daftar warga | Tabs Rumah tangga/Individu; RT, ack, whereabouts, priority and needs filters; search. | No public details; unknown status separate; list accessible; scope. |
| UI22 · Detail rumah tangga | Household info, members and authorized status per individual; ack per cycle, need/case independently, history. | No all-family arrival auto; access based role; add roster and follow-up links. |
| UI23 · Penugasan | Case/request/person/household context, eligible PIC, kind, reason, due review, version. | Online admin; no auto dispatch; review unsafe area and official guidance; no false success. |
| UI24 · Pindai QR | First-time camera rationale; camera frame with close; pause on read; preview minimal pseudonymous event, device/trust label, local reported time, “belum dikonfirmasi server”; Simpan catatan/Batal. | Permission denial fallback sync normal. Verified/duplicate/invalid/unknown/expired/revoked/collision separate states; invalid cannot import. Scan duplicate no new record. Never show raw key/payload. |
| UI25 · Review & penyelesaian | Tasks, help and cases independently; review actor/evidence, resolution reason, carry-over. | Task completion does not resolve need or mark arrival; explicit review. |
| UI26 · Tinjau pembaruan | Banner update; exact old/new report fields and official timestamps, previous cycle coverage; action “Tetap pada siklus lama” with label or “Buka siklus baru”. | Show impact: old ack historical, new denominator, unresolved work retained. Online-only confirm; supersede atomic; on 409 reload. Routine/unchanged updates not presented as new without domain decision. |
| UI27 · Cakupan wilayah | Info ack per RT and evacuation per RT separate segmented views, numeric counts, verified vs reported vs disputed, as-of, map drilldown. | No hazard heatmap; pending not counted; zero denominator N/A. |
| UI28 · Penugasan outreach | Household/area and active cycle version; reason “Belum terkonfirmasi”; choose eligible active volunteer, purpose “Penyampaian informasi”; review/assign. | No help request required; no inferred emergency; online only, duplicate active outreach prevented; if already acknowledged refresh and reassess. |
| UI29 · Roster & readiness | Area, household, resident tabs; add/edit/deactivate online, last verification/source, duplicate candidates, unknown fields; CSV P1. | No deleting active snapshot; person without account; permissions; no NIK/KK. |
| UI30 · Kelola akun & izin | Provision username, one-time temp password, force change, explicit household/person and RT/site/op grants, revoke/reset. | No plaintext persisted, no role self-grant; reset revokes keys/sessions; offline blocked. |
| UI31 · Inbox | Unread filter, official version, cycle, operation, task and review items; last server contact, SSE state. | Open exact scoped entity, mark read locally only; disconnected, stale, empty, expired; no guaranteed background delivery. |
| UI32 · Guest home | Latest approved public report, nearby/relevant/latest tabs, map, guides, Masuk CTA | No resident or community operational data; offline cache/empty; disclaimer and source. |
| UI33 · Peta gunung | Map/list toggle, locate button, search, nearby/community/latest views, marker mountain + level raw, distance and source sheet | Manual region on permission denial; no coords list only; tiles failed list; no safe radius. |
| UI34 · Peta operasional | Layer toggles and accessible legend; RT coverage separate from hazard; shelter, assembly, health, office and aggregate assistance markers; selected marker bottom sheet | No invented polygon, no household points, role-specific layer, as-of, no automatic destination selection; UI51 route on explicit request. |
| UI35 · Detail individu | Minimal name/ID, age band, household/RT, profile review/source, needs, priority with reasons, last observed and last verified, current cases | No public PII, no diagnosis, permission-aware, stale and unknown distinct; edit online. |
| UI36 · Form roster & kebutuhan | Create/edit person, household, age band, optional needs categories and provenance, complete assessment, review/duplicate panel | No exact birthdate/NIK, unknown not routine, data access warning; no snapshot mutation without amendment. |
| UI37 · Prioritas pendampingan | Queue filters operational bands, RT, case status; reason chips, PIC, assessed_at; unassessed explicit; override sheet reason/expiry | No numerical risk score or medical triage, no automatic dispatch; urgency referral; stale rule version. |
| UI38 · Operasi evakuasi | Operation list, official reference, mode, targets, site selection, draft/open/close/amendment confirmation | Online authority gate, explicit snapshot, no automatic open from level; unresolved at close; drill distinct. |
| UI39 · Keberadaan warga | Person list, verified location vs latest report, timestamps, conflict/pending; self-report/observer action if authorized | No permanent Aman, no unknown=missing; pending not authoritative. |
| UI40 · Posko & fasilitas | Search and map, status unknown/open/limited/closed, capacity nullable, verified current occupancy, visitors, as-of, facilities and source | No automatic relocation; invalidate selected destination if closed, no zero for missing capacity; closure warns current residents; public sanitized. |
| UI41 · Rapid check-in | Cached search by person/RT/household, individual unchecked by default, physical observation checkbox for each, confirm count, result per person | No registration barrier, visitor flow; event each, partial result/retry; target <10s in test. |
| UI42 · Checkout/transfer | Current verified site, intended site, explicit departure vs arrival, method/evidence, timestamp and pending receipt | Do not infer arrival from departure; version conflict review; site grant. |
| UI43 · Rekonsiliasi & visitor | Conflict comparison (both evidence, observed vs received), unidentified visitor case, assign reviewer, match candidate, resolution reason | No auto merge, preserve evidence, current disputed bucket; online authorized resolution. |
| UI44 · Contingency offline | Banner Catatan sementara, authority reference from radio/paper, journal id, scoped person/site/visitor observation, queue and online mapping review | Only preauthorized lease, no formal open; expired paper fallback, no counts before acceptance. |
| UI45 · Follow-up queue | Cases by RT, issue/need/unknown/conflict, band, age, PIC, due review, next action; link task and evidence | No medical triage, one active case/context/reason; manual escalation, no dangerous search. |
| UI46 · Handover shift/perangkat | Outgoing pending count, unresolved cases, incoming authorized acknowledgement, sync/relay before revoke, lost device workflow | No secret sharing; preserve pending, no recovery guarantee. |
| UI47 · Latihan | Mode switch only authorized, SIMULASI LATIHAN permanent banner, same operation/ack flows, separate evaluation | No broadcast/push to real operation; namespace isolation. |
| UI48 · Keluarga | Authorized household members, reported vs verified whereabouts, needs and help; optional officer-mediated reunion | No public search; child/privacy protections; status never safe. |
| UI49 · Laporan agregat (P1) | Select operation/cycle and area, as-of, counts, export preview suppressed small cells, government format unverified | No names/IDs, drill watermark, scope; download after permission. |
| UI50 · Review prioritas & preferensi notifikasi | Rule version, old/new reasons, authorized override, notification permission/settings and test local feedback | No false realtime claim; background provider conditional; denial no blocking; no medical data on lockscreen. |

## 8. Microcopy and data fixture
Use exact source `MAGMA Indonesia, PVMBG`, official issue/update time, `JAGA bukan kanal peringatan resmi PVMBG`. Fixture permanent SIMULASI, live reports not mixed with synthetic operational emergency. `Konfirmasi penerimaan informasi` not `Saya aman`; `Keberadaan belum diketahui` not `Hilang`; `Kedatangan terverifikasi pada ...` not `Aman`; `Tersimpan sementara, belum diterima server`; `Catatan sementara — menunggu rekonsiliasi`; `Kebutuhan mendesak dilaporkan — tinjau petugas berwenang`; `Profil belum dinilai` not routine; `Kapasitas belum diketahui`; `Data terakhir diterima ...`; `Pembaruan tidak dapat diambil, menampilkan data tersimpan`; `Tidak ada izin kamera — gunakan sinkronisasi normal`; `Tidak ada izin lokasi — pilih wilayah`; `Posko ditutup menurut petugas`; `Penerimaan informasi bukan verifikasi keberadaan atau keselamatan`. No exact age or disease in mock. Synthetic consistent PRD fixture: Desa Contoh RT01/02, 12 households (7/5), 24 people (14/10), 16 targets (10/6), 7 ack, 10 shelter/2 assembly/1 departed/1 reported transit/2 unknown, 2 help/3 tasks, sites A/B, one separate visitor if demo. Gunung Contoh level unavailable; no real QR scannable; synthetic markers only. Use independent counts, unknown bucket, dispute after conflict separate from current verified, pending overlay. Needs categories overlap. No invented official alert or actual household data. Priority example synthetic: assessed elder independent routine, adult urgent reported review, mobility support priority, unknown profile unassessed; not a risk rank. 

## 9. Prototype flows
Guest denied GPS -> manual region -> map list -> official report detail -> login; first password change -> bootstrap -> Warga; ack multichannel & assistance pending; RT create roster + needs -> priority review -> case assign; desa draft+open operation with authority ref -> target snapshot; relawan assigned observation offline -> rapid check-in individual -> restart -> QR relay -> server receipt -> counts; competing shelter arrivals -> review both -> correction; check-out/transfer and external verified site; contingency no open op -> provisional journal -> QR/pull -> approved mapping; visitor care without roster -> case match review; shift handover unresolved cases and pending; drill isolated; SSE hint -> pull -> inbox, app background no claim; map tiles fail -> list. Test light/dark, 320dp, 200% text, permission denied, stale and revoked.

## 10. Figma / Stitch / Flutter handoff
Pages 00 Cover/Decisions, 01 Tokens (light/dark variables), 02 Components, 03 Guest/Shared, 04 Warga, 05 Relawan/Posko, 06 RT/Desa, 07 Map/Offline/Conflict, 08 Prototype, 09 QA. Auto Layout with text wrap, accessible names, semantic variables; no fake click interactions in final Figma. Map visuals schematic only. Export icons/assets permitted license, no remote font runtime. Implement using ThemeData + ThemeExtension, Riverpod typed state, go_router permission-aware, no direct HTTP in widgets; reusable widgets shared; Satria owns data/map/QR engine, Farros visual markers/sheets and screens, Iqbal contracts. Google Stitch prompts in STITCH_PROMPT.md, use one project, sequential batches, no assumption of automated import capability. UI QA screenshot device+size+theme+state, review contrast, scope, copy, data counts, no fake official logo, reduced motion, offline variants. Link evidence in PR and WBS.

## 11. v0.6 screens and states (preserve UI01–50 + UI01B)
New screen IDs are incremental, not a new navigation system. Existing Guest/Warga Peta links to route detail; Relawan Tugas/Posko and Koordinator Ringkasan/Peta expose reporting/verification by scope. Warga and guest may view authorized public corridor without login; report requires login. Recovery cards appear in Warga Beranda/Keluarga and coordinator Operasi. Explicit mode badges persist. Existing four presentation shells can share components but distinct role capabilities/site grants must be enforced; do not collapse RT/desa or relawan/posko authority.

| ID | Layout | Behavior / variants |
|---|---|---|
| UI51 Rute ke posko | map/list, selected destination and verified start, mode/profile, route distance and source/version | GPS permission denied→manual verified node; outside graph/no connector→no route; no auto destination. |
| UI52 Detail koridor | polyline + ordered segments, source/as-of, alternative and conditions | Cobalt line current eligible, amber dashed uncertain, red x blocked, gray stale; map schematic label for fixture; no green safety. |
| UI53 Laporkan akses jalan | select edge/map pin, GPS optional, direction, category, observed time, note | pending/offline draft/retry; unknown edge review only; photo P1 optional; no encourage hazardous observation. |
| UI54 Verifikasi akses | report queue, evidence comparison, current restriction and expected version, approve/reject/reopen | grant scoped, reason/source/review due required, stale conflict; no self approval by default. |
| UI55 Rute berubah / tidak tersedia | invalidation sheet, previous path crossed out, recompute CTA, authority guidance | closure, changed graph, destination closed, stale/offline, NO_ROUTE; never automatic transfer; no stale route as current. |
| UI56 Kesiapsiagaan | phase card, verified posko readiness, available corridor and guides | no alert inferred; checklist P1; source and review status. |
| UI57 Pemulihan keluarga | return observation separate from needs, own scoped requests/history | checkout != return; unresolved support persists, no auto mark safe. |
| UI58 Kasus pemulihan | coordinator queue, category, scope, PIC, status, next review | link to original request/op; assign/review with CAS, no public personal details. |
| UI59 Detail tindak lanjut | source case, event timeline, evidence and resolution/reopen | independent whereabouts, note/actor/time, pending vs accepted; no fake success. |
| UI60 Evaluasi operasi | aggregate information coverage, target whereabouts buckets, unresolved help, route changes and review latency | as-of, denominator, N/A, suppressed external small cells; no claim field outcome. |

Microcopy: `Rute berdasarkan koridor terdaftar, bukan jaminan keselamatan`; `Akses dilaporkan terganggu, menunggu verifikasi`; `Rute sebelumnya tidak berlaku`; `Tidak ada rute yang memenuhi kondisi saat ini. Ikuti arahan petugas`; `Data rute terakhir tersimpan ...`; `Catatan kepulangan bukan penilaian kelayakan rumah`; `SIMULASI - bukan informasi resmi`. Use direct readable labels and icon/line patterns, not color alone. Add `RouteCard`, `RoadStatusChip`, `RouteInvalidationBanner`, `RoadReviewCard`, `LifecycleSection`, `RecoveryCaseRow` as shared widgets; all light/dark, loading/empty/error/stale/denied/conflict/fixture/drill variants. No destructive change to existing UI01–50; test 320dp, 200% text, actual device. Flow links in FLOWCHART.md.
