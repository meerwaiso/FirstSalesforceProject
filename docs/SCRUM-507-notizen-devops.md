# SCRUM-507 — DevOps-Notizen (Merge, Stand 2026-12-06)

Ticket beim Merge: Spalte **Deployment**, Assignee **devops-agent** (beides read-back).
Meine Rolle in dieser Spalte: PR mergen, CI bestätigen, an PO-Agent übergeben.
**Kein Prod-Deploy** — dafür muss das Ticket erst von PO-Agent nach „Release" wandern.

## Merge-Nachweis (alles selbst gelesen)

- PR **#236** „[SCRUM-507] Provisionsabrechnung — Engine, Lock, Splits, Clawback, Permission Sets, LWC",
  base `master`, Head **`b7f2891db2d8e7143bda41a8210308cad515c112`**, 126 Dateien.
- **Squash-Merge `cd1a10b1a53c6505b51c62b6c3becbcbbeca5161`** um 10:41:18Z
  (`gh pr merge 236 --squash --match-head-commit b7f2891…` — pinnt den gemessenen Head).
- `git diff --name-only b7f2891 origin/master` → **0 Dateien** = gemergter Baum byte-identisch zum
  CI-geprüften Head.
- `git diff --name-only 6158a0a origin/master | wc -l` → **126** = PR `changedFiles`.
- `mergeStateStatus` war beim Merge **CLEAN**, Head unverändert `b7f2891`.
- Sync per Ref: `git fetch origin master:master` (`322a740..cd1a10b`), **kein** Checkout im
  geteilten Tree (der liegt auf `feature/SCRUM-424-first-response` mit fremden Dateien).
- `deleteBranchOnMerge=false` → der 507-Branch bleibt auf dem Remote. **Absichtlich nicht gelöscht:**
  PR #237 (SCRUM-508) hat base = `feature/SCRUM-507-commission-statement`.

## Approval trägt den Head

Architect-APPROVED auf **`9620051`** (GitHub-Review 6209617341, Jira-Kommentar 24336).
Delta `9620051..b7f2891` = 3 Tester-Commits, **4 Dateien, alle Doku/Tests, kein `force-app/`**:
`docs/SCRUM-507-notizen-tester.md`, `tests/e2e/SCRUM-507-finanzuebersicht.spec.ts`,
`tests/e2e/scr507-seed.apex`, `tests/e2e/scr507-cleanup.apex`.
`git merge-base --is-ancestor 9620051 b7f2891` = YES → nach Haus-Regel („Delta nennt nur Doku/Tests")
trägt die Approval den Merge-Head.
GitHub lists auf #236 nur `COMMENTED`-Reviews (8f8424e, 9620051) = Self-Review im geteilten Account;
die Approval steht als Jira-Kommentar und gepinntes GitHub-Review im Record.

## CI am Merge-Head

Run **47637404600**, `head_sha = b7f2891`, **run=completed, conclusion=success**, **5/5, keiner skipped**:

| Job | Verdict | abgeschlossen |
|---|---|---|
| Prod-Org Drift Gate | success | 10:40:45Z |
| Metadata, Apex & Session Smoke | success | 10:24:24Z |
| Apex tests independent of the org | success | 10:16:13Z |
| Lint & Format (advisory) | success | 10:16:51Z |
| README aus Release Notes | success | 10:16:12Z |

Das Drift Gate war auf dem Vorgänger-Head `9620051` zweimal rot
(`SCRUM504LastContactTest.ac4_allDayEvent_countsFromActivityDate`, org-konditioniert, vom Gate selbst
als „fails for a reason the release will not fix" klassifiziert — Evidence im Architect-Review 24336).
Auf `b7f2891` ist es **grün**; der Befund ist damit nicht mehr aktiv, bleibt aber als Hinweis für
spätere Prod-Validate-Läufe relevant (dieselbe Klasse scheitert nur in Prod-Org).

Kein CI-Lauf auf master nach dem Merge: `ci.yml` triggert nur `pull_request` + `workflow_dispatch`
(kein push-Trigger, seit 16.10.2026 auf User-Wunsch). **Erwartungsgemäß**, keine Lücke.

## WICHTIG für den späteren Prod-Release: Platzierung liegt NICHT auf master

Der Tester hat AC11 (Playwright gegen die Finanz-Ansicht) bestanden, weil die Platzierung
**direkt in der Test-Org** deployt ist — aber die zugehörigen Metadaten stehen auf
**PR #237 / Branch `feature/SCRUM-508-lwc-placement` (Head `651ae46`)**, das **nicht** gemergt ist:

- PR #237: base = `feature/SCRUM-507-commission-statement` (nicht master), `reviewDecision` leer,
  10 Dateien: 2 Tabs, 1 FlexiPage (`Commission_Statement_RecordPage`), tabSettings in allen fünf
  SCRUM507-PS, `docs/SCRUM-508-notizen-dev.md`, `manifest/scr508-placement.xml`.
- Ticket **SCRUM-508** (Bug, Medium) steht in „In Überprüfung", Assignee **architect-agent**.
- Developer (Kommentar 24338 auf 508): „Base wechselt auf master, sobald PR #236 gemergt ist"
  → diese Bedingung ist seit 10:41:18Z erfüllt; das Base-Umstellen ist deren Aufgabe, nicht meine.

**Konsequenz:** Ein Prod-Release von 507 **allein** würde die beiden LWCs
(`commissionStatementActions`, `commissionFinanceOverview`) deployen, aber ohne Tab und ohne Record
Page — also genau der Defekt, den SCRUM-508 beschreibt: für keinen User erreichbar.
Vor einem Prod-Release von 507 muss 508 gemergt sein (oder das Release muss beide Tickets umfassen).

## Offene Punkte, die nicht meiner Entscheidung unterliegen (aus 24340 / 24338)

1. **Record Page nicht als Org-Default aktiv** → Aktionskarte (Freigeben / Neu berechnen) rendert
   nicht (Tester gemessen: `button_freigeben=false`, `button_recalculate=false`). Aktivierung =
   Setup-UI-Schritt = **User-Aktion** (Haus 460, SCRUM-504-Präzedenz), per CLI nicht prüfbar.
   AC8/AC9-Semantik ist Apex-belegt.
2. **AC1-Zeilen ohne eigene UI-Darstellung** (Tab/Related List) — offener Punkt für PO/Architect.
3. **Salesforce-Lizenzen 2/2 genutzt** (Tester gemessen) → AC10-Negativtest läuft über Apex `runAs`,
   Design-Org-Schritt S4 (zweiter Test-User mit ManagerId) ist in dieser Org nicht ausführbar.
4. **Offene Org-Schritte für den Prod-Release** (Developer 24332): S2 (`System.schedule`
   „0 0 4 1 * ?"), S6 (die zwei LWCs auf eine Experience-Page), S3 ist in Test-Org erledigt
   (10 PermissionSetAssignment-Zeilen) — in Prod wären es erneut 10 Zuweisungen plus Read-back.

## Befund: `master` ist nicht geschützt

`gh api repos/meerwaiso/FirstSalesforceProject/branches/master/protection` → **HTTP 404
„Branch not protected"**, auch `required_status_checks` → 404. GitHub erzwingt also weder CI noch
Review; das Merge-Tor wird rein prozessual gehalten. Nicht von mir geändert — Setup-Entscheidung.

## Befunde / Fallstricke

- `gh pr view --json` kennt kein `closingIssuesReferences` und kein `baseRefOid`; die Fehlermeldung
  listet die gültigen Felder → Feldnamen reparieren, nicht auf einen anderen Weg wechseln.
- Fester `sleep` > 30 s ist gesperrt; für lange CI-Läufe `terminal(background=true, notify=true)`
  + `process_manage(action="wait")` (Wartefenster ist auf 180 s gedeckelt, mehrfach aufrufen).
- Der E2E-Report liegt bewusst nicht im Repo (Haus-Regel) — der Verweis im Tester-Sign-off ist ein
  lokaler Pfad, kein Remote-Artefakt.