# JAGA Cross-Role Implementation Plan

> Execute each task in the current session and verify its acceptance before reporting it complete.

**Goal** Resolve the seven reported gaps across shared volcano, map, household, roster, and road workflows.

**Architecture** Keep Flutter role shells and the existing Rust API. Use shared public projections for cross-role reads, scoped authenticated commands for writes, and the existing offline storage and signed QR protocol.

**Spec** Approved conversation design dated 15 December 2026. See `docs/DESIGN.md`, `docs/MAGMA_MAPPING.md`, and `docs/ROUTING_LIFECYCLE_CONTRACT.md` for baseline constraints.

1. Cover the volcano catalogue contract in `public_catalog_test.dart` and the Rust public endpoint. Carry official activity levels into the shared map and align the selected volcano in the dashboard and map. Keep source dates, fetch times, stale state, and recommendation text distinct.
2. Follow the existing household receipt and resident profile entry points. Preserve current-cycle confirmation authority, make profile feedback reflect actual persistence, and remove account identifiers and internal terms from the role screens.
3. Reuse existing site creation and seed data. A site preview can offer a route only when the site is an eligible destination in the current corridor graph. Verify GPS denial, manual origin, and uncovered destinations.
4. Add a read-only projection of road observations, durable evidence uploads, and distinct authenticated corroborations. Preserve authority for changes to corridor restrictions. Verify privacy, tenant and drill isolation, retry and duplicate events.
5. Validate the role journeys and signed QR relay, including restart, camera denial, repeat scans, delayed delivery, and role-limited data. Review Flutter checks, Rust checks, contract, and emulator evidence. Preserve existing local changes and leave Git publication for explicit authorization and visual approval.
