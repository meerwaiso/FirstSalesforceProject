# SCRUM-497 dev notes — gate r13 (ADR-14 round)

- ADR-14 switch: `AccountDuplicateController.precheck(name,city,website,platformAlerts)` is the
  shipped entry point; the 3-arg form became an internal helper.
  MEASURED Aura rule: `Overload of AuraEnabled method: precheck overload is not permitted`
  (deploy job 0AfWU00000daSKH0A2, problems at 43:45 and 63:45) — one @AuraEnabled name per class.
- `customercreate.js` derives `platformAlerts` from an EXACT `window.location.origin` match against
  `PLATFORM_ALERT_ORIGINS` (Prod-Org instanceUrl only, read back via `sf org display --json`;
  no substring match — the cmp route is identical in both orgs). Test-Org runs the flag-off path;
  AC1a-prime is scored there.
- Gate r12 was a wrong call, not code: `SCRUM497ServiceTest` does not exist — the branch carries
  eight `SCRUM497*Test` classes. Repaired list → gate r13 GREEN.
- Gate r13: validate + in sync + run GREEN. 34 tests, 100 %, run 707WU00001XmbPW, org wide
  coverage 87 %.
- Deploys to Test-Org this round: controller alone (Changed), LWC + Custom Links via
  `manifest/scr497-phase4-ui.xml`, both changed test classes via `--metadata "ApexClass:..."` +
  RunSpecifiedTests (deploy job 0AfWU00000daPZK0A2, 9/9 in-run, 0 errors).
- E2E: spec navigates the cmp routes the deployed Custom Links carry (`c__customercreate`,
  `c__customerduplicates`); AC1a-prime falsifiable pair on `c__customercreate` (pair listed before
  the record exists; non-matching candidate saves silently, record cleaned up via `sf data delete record`).

# Round 14 — cmp render blocker: measured, escalated (2026-12-01 23:0x–23:3x, Test-Org)

MEASURED (throwaway probes `tests/e2e/_probe497o..ab.spec.ts`, single session, control-vs-subject):
- `cmp/c__customercreate` delivers the FULLY COMPILED definition (`auraCmpDef?_def=markup://c:customercreate`
  status 200, 6,385 bytes; after both fix attempts the delivered body carries the NEW code:
  `function*` count 0, `saveCustomer` body promise-style) — but the component element is NEVER hosted
  (0 host elements; bodyLen 467).
- CONTROL same route form: `cmp/c__customerduplicates` HOSTS `C-CUSTOMERDUPLICATES` (bodyLen 1281);
  `cmp/c__definitelymissing497` → "Page not found" (bodyLen 533). So cmp resolves components and hosts
  some — the create component alone fails to instantiate.
- Fix attempt 1 (async/await → promise chains): measured dead. Fix attempt 2 (@salesforce/schema imports
  → read-back literals 'Account'/'Name'/'BillingCity'/'Website'): measured dead. Both deployed to Test-Org
  (commits 71fc6f3, 27538b8) — shipped state is 27538b8, functionally identical to the schema-import form.
- The org's OWN failure report is unreadable through Playwright: `page.on('request')` sees 0 same-origin
  POST bodies (probe ab, url/postData function-vs-property access both fixed); `page.on('response')`
  35 matching entries ALL carry empty postData; `resp.requestPostData` is not a function (probe v).
- Toast `Sorry to interrupt — CSS Error` appears on BOTH cmp routes (also on the working
  customerduplicates) → it is noise, not the cause.
- `/lightning/flexipage/<FlexiPage Id>` for both AppPages (New_Customer_checked 0M0WU00000FJiKr0AL,
  Customer_Duplicate_Overview 0M0WU00000FJfd70AD) serves nothing usable either (probe p).

OPEN DECISION (posted to Architect, SCRUM-497 comment + PR #229): reroute AC11/AC12/AC13 (UI reachable
via named route) and AC1a-prime away from cmp/c__customercreate, or decide the component stays AppPage-only
with the check-before-save contract kept Apex-gate-only.
