# SCRUM-497 dev notes — round 16 (2026-12-02, after the Tester round-13/14 rework)

Round 13/14 dead ends (kept in docs/SCRUM-497-dev-notes-r13.md, -r15.md): removing
`async`/`await` and removing the `@salesforce/schema/*` imports left
`cmp/c__customercreate` hosting nothing (measured again on 2026-12-02:
bodyLen 515, hosts []).

## Round 16: the one structural difference that was left

`grep` over every component in the repo: `customercreate` was the ONLY component
without `import { LightningElement } from 'lwc'`. Confirmed with the house linter
(`npm run lint`, measured on the shipped file):

    force-app/main/default/lwc/customercreate/customercreate.js
       35:49  error  'LightningElement' is not defined   no-undef

`class NewCustomerChecked extends LightningElement` therefore compiled against an
unbound name: the org delivered the definition but never instantiated it — which is
exactly the symptom the Tester measured (definition present, 0 host elements,
identical byte counts for the two fix attempts).

Fix: add the import (04e1395).

## Measurements after the fix (Test-Org, deploy 0AfWU00000dc8ZC0AY, 20:21)

Probe: `npm run test:e2e:smoke` first (fresh storageState), then the route probe
`_probe497route.cjs` (Playwright, same session form as the house suite):

| route | hosts | inputs | buttons |
|---|---|---|---|
| `/lightning/cmp/c__customercreate` | C-CUSTOMERCREATE | 1 | 9 |
| `/lightning/cmp/c__customerduplicates` | C-CUSTOMERDUPLICATES | 1 | 9 |
| `/lightning/flexipage/New_Customer_checked` | [] (redirects to `/lightning/page/home`, title "Home | Salesforce") | — | — |

So SCRUM-498 repro step 1 (cmp route: no component element) is FIXED at 04e1395.
Step 3/5 (the FlexiPage has no direct URL) is unchanged — the unmanaged FlexiPage
served by `AppPage:New_Customer_checked` (Id 0M0WU00000FJiKr0AL, ApiSetup
`http://` Url) has no `/lightning/flexipage/<DeveloperName>` route. Per ADR-14 the
entry point in the shipped design is the Account layout customButton opening the
cmp/AppPage target, and the Tester's spec navigates the cmp form
(tests/e2e/SCRUM-497-customer-duplicates.spec.ts:132) — which now hosts.

## Deploy / test state at 04e1395

- LWC redeployed alone: `sf project deploy start -o Test-Org -d
  force-app/main/default/lwc/customercreate -l RunSpecifiedTests -t
  SCRUM497ControllerTest` → Status Succeeded, Deploy ID 0AfWU00000dc8ZC0AY,
  validate run 7/7 passing (job 0AfWU00000dc3pe0AA).
- Apex sources are untouched by this fix; `apex-gate.sh` was not re-run in this
  round, so no new Apex coverage number is claimed here — the round-15 numbers
  in the PR body still describe the Apex head, and the CI job re-measures it.


## For the next agent

- The spec's markers ('Save customer anyway', 'Nothing is merged') are reached
  through the cmp routes; do not switch to `/lightning/c/<DeveloperName>` or
  `/lightning/flexipage/<DeveloperName>` — measured to bounce to Seller/Home.
- Probe files `_probe497*.cjs` in this worktree are diagnosis scaffolding, not
  committed.
