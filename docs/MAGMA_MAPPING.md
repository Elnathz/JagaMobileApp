# MAGMA mapping — v0.5 live integration gate
**UNVERIFIED.** User-provided official documentation URL: https://documenter.getpostman.com/view/8106830/2sBY4Mu1rW#7d5f7657-6315-487d-af93-893d13a64d0c . The assistant's access failed; team may have access from briefing. Iqbal reads sanitized exported collection/official docs, never guess routes or inspect undocumented endpoints. No credentials in docs or prompts. `MAGMA_MODE=fixture` local until actual verified mapping and authorized credentials. Live scheduler fails closed if endpoint/limits/TTL unset. 

| Required integration | Actual method/path/params | Response source field, type/unit/null | Cache/quota/error/permission | Status |
|---|---|---|---|---|
| Auth | TBD from official collection | bearer field/expiry/disable behavior TBD | 1 login attempt/hour maximum per rulebook, reuse; actual error contract TBD | Unverified |
| Volcano catalogue | TBD | upstream id/name/lat/lon nullable, coordinate order/datum | pagination, licenses and rate limits TBD | Unverified |
| Activity status | TBD | exact level and title, timestamps/timezone | cache/freshness/revision | Unverified |
| Reports/recommendations | TBD | raw official content, source ID/version/order, recommendation nullable | retention/redistribution, TTL | Unverified |
| Optional KRB/GeoJSON | TBD if officially provided | geometry, CRS/version/legend | approved data source/rights | Conditional |
| Error/rate-limit | TBD | code/header/body, Retry-After if provided | documented minute/day quota | Unverified |

Record actual endpoint name, method, headers (names only), query/path params, pagination, sample redacted response, nullable/type, source time, official attribution and known errors. Confirm source coordinate accuracy and material version hash; fetch time excluded. Do not equate nearby distance with risk. Document permitted caching/redistribution after event; if coordinates absent list only or separately verified source, never invent. App secrets/backend token server only; mandatory cache and polling >=3s, actual quotas from official docs, no attack/scan/fuzz. Distinguish live, partial, cached/stale, unavailable and synthetic fixture. Validate against official source using authorized permitted calls only. Gate G01/G06; live demo not proven until recorded. Rulebook unchanged.
