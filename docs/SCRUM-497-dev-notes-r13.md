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
