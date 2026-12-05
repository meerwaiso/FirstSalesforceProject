# SCRUM-503 — save-confirmation key mismatch (notes)

- Defect: `customercreate.js` read `res.created`; controller Map keys are
  `rows/id/saved/name` (AccountDuplicateController.cls lines 91–94). Fix = reader side
  `res.saved === true` (Architect decision, SCRUM-503 comment 24253 — Apex Map stays).
- Dead read `res.firstError` (key never put) removed; generic wording kept as fallback.
- Measured: JS-only +4/−2 at head `58e5982` (Tester re-read 58e5982 independently).
- Two-sided key grep after the fix: reader reads only `saved/id/name/rows`; controller puts
  exactly `rows/id/saved/name`. No other mismatch.
- LWC bundle redeployed to Test-Org (deploy start, source-dir lwc/customercreate, NoTestRun).
- Contract to stay green: SCRUM-497 spec line 216 `toContain('Saved:')`;
  SCRUM-502 spec: page text contains `Saved:` AND the saved record's name
  (`TEST-SCRUM502-R4` is the fixture name the Tester sweeps).
- Hazard (Tester): SCRUM-497 and SCRUM-502 specs create/sweep the same
  `TEST-SCRUM502-*` fixtures — never overlap two runs, false reds otherwise.
- Apex code untouched this round; gate re-run happens after the E2E run finishes (fixture
  sweeps must not overlap an Apex test run on the same org).
