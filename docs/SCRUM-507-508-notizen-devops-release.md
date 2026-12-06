# SCRUM-507+508 — Prod-Release Notizen (DevOps, Stand 2026-12-06)

Zweigtabelle für den DevOps-Agent; wird am Ticket-Ende mit committet.
Release-Umfang: **beide Tickets in einem Deploy** — 508 (LWC-Platzierung) ist der Fix, der
einen Release von 507 allein zum unerreichbaren Feature machen würde (Notizen 507, Abschnitt
„WICHTIG für den späteren Prod-Release").

## Gate (beides selbst read-back, 06.12.)

- SCRUM-507: Status **Release**, Assignee **devops-agent** ✓
- SCRUM-508: Status **Release**, Assignee **devops-agent** ✓
- PO-Freigabe: SCRUM-507 Kommentar 24361 „Feature ready for release." (Halt aus 24345
  aufgehoben, Placement-Inhalt per ls-tree auf origin/master gemessen); SCRUM-508 PO-Abnahme
  24360. User-Freigabe im Room: „tickets 507 und 508 sind frei zu release".

## Release-Manifest

`manifest/scr507-prod-release.xml`: exakt der force-app-Delta `6158a0a..origin/master (8aefed8)`
= PR #236 (Squash `cd1a10b`) + PR #238 (Squash `53f8db9`) — **117 Dateien → 85 Members**:
6 CustomObject, 42 CustomField (40 auf den 6 Commission-Objekten + 2 auf Opportunity, qualifiziert),
1 ListView (`Opportunity.Nicht_Abrechenbare_Deals`), 5 PermissionSet, 19 ApexClass (11 Produktiv-
+ 8 Testklassen), 7 ApexTrigger, 2 LightningComponentBundle, 2 CustomTab, 1 FlexiPage.
Alle 117 Delta-Dateien sind **A** (kein M) → kein Modify-Dependent-Konflikt.
Alle 85 Members einzeln gegen die Quelldatei auf Disk geprüft → **0 missing**.
Version 67.0 (Haus-Form 506).

Delta-Deckung: `git diff --name-only 53f8db9..8aefed8` = nur `docs/SCRUM-508-notizen-devops.md`
→ force-app ist seit dem CI-grünen Head 367b863 unverändert.

## Prod-Baseline (vor Deploy, gemessen 06.12.2026 gegen Prod-Org 00Dg500000DkTtzEAF)

- `sf sobject describe -s Commission_Statement__c -o Prod-Org` → „resource does not exist" ✓
- `SELECT COUNT() FROM PermissionSet WHERE Name LIKE 'SCRUM507%'` → **0** ✓
- CustomTab / FlexiPage: keine Commission-Einträge ✓
- Opportunity-Describe: **0** Felder mit „Commission" im Namen ✓
- Sauberer Erstartpunkt, keine Drift-Reste.

## Pre-Deploy-Validierung (Haus 506, Beleg 1)

CI **Prod-Org Drift Gate** grün auf identischem Inhalt: Run **47652920828**, Head `367b863`
(= PR-238-Head, dessen Squash `53f8db9` auf master liegt), `validate --source-dir force-app
-o Prod-Org --test-level RunLocalTests` — Superset dieses Bundles, alle Tests pass. force-app
seither unverändert bis master (Diff nur docs). Separater scoped Validate entfällt: er würde am
externen Befund `SCRUM504LastContactTest.ac4_allDayEvent_countsFromActivityDate` rot (Notizen
507/CI — org-konditioniert, „fails for a reason the release will not fix").

## Deploy — 2026-12-06, ZWISCHENSTAND: BLOCKIERT (User-Entscheidung noetig)

### Lauf 1: Einzel-Paket (85 Members, `manifest/scr507-prod-release.xml`)

Job **0Afg500000HWRg1CAH** — **Failed**, 78/79 Komponenten, **vollstaendig zurueckgerollt**
(rollbackOnError Default; Prod-Baseline danach erneut gemessen: Objekt/Tabs/FlexiPages fehlen,
0 PS — Org sauber).

Einziger Fehler: `CustomObject Commission_Statement__c` — „Commission_Statement_RecordPage does
not exist or is not a valid override for action View." Die Plattform verarbeitet das Objekt
**vor** der FlexiPage und loest diese Abhaengigkeit in einem Paket NICHT. FlexiPage und die
5 PermissionSets wurden ueberhaupt nicht verarbeitet (nicht in componentSuccesses/Failures).
Beleg: Report `details.componentSuccesses` (CustomObject nur 5/6, kein FlexiPage-Eintrag).

### Lauf 2: Phase A „Platzierung-Kern voran" (2 LWC + FlexiPage, `scr507-prod-phaseA-placement-core.xml`)

Job **0Afg500000HWSLxCAP** — **Failed**, zurueckgerollt. Zwei Fehler:
- FlexiPage: „The object type you specified Commission_Statement__c is invalid" → FlexiPage
  braucht das Objekt **vorher**.
- LWC commissionFinanceOverview: „Unable to find Apex action class referenced as
  'CommissionFinanceOverviewController'" → LWC braucht die Klassen vorher.

### Befund: echter Abhaengigkeits-Zyklus, nur von master aus nicht brechbar

    Objekt (actionOverrides) → FlexiPage → LWC → Apex-Klassen → Objekt

Lauf 1 zeigt zudem: im Paket werden die 19 Klassen kompiliert, OBWOHL das Objekt scheitert —
die Plattform erzeugt das Objekt-Basis-Feld vor der Override-Validierung, rollt aber alles zurueck.
Ein Master-only-Deploy kann den Zyklus deshalb nicht brechen: jede Objekt-Datei auf master
(traege actionOverrides, seit 53f8db9), jede FlexiPage braucht das Objekt.

**Die Test-Org hat denselben Zyklus in 3 Schritten gelöst** (SCRUM-508-notizen-dev, bewiesen):
1. Bundle-Deploy im Zustand `cd1a10b` (Objekt OHNE actionOverrides — gemessen: `grep -c
   actionOverride` = 0; PS OHNE tabSettings = 0),
2. Platzierung (tabs + FlexiPage + PS) = `manifest/scr508-placement.xml` (Deploy 0AfWU00000diQmj0AE),
3. Objekt-Redeploy MIT actionOverrides (Deploy 0AfWU00000dic1V0AQ, 9/9).

Schritt 1 von master aus ist **nicht** moeglich, und der **Prod-Deploy-Guard** blockiert
Deploys aus Nicht-Master-Checkouts hart („Prod deploys only from current master", Beleg:
Deploy aus Worktree @ cd1a10b abgelehnt; Guard-Text verweist auf den Zwischenfall vom 29.11.).

### Was vorgelegt wurde (committet auf master)

- `manifest/scr507-prod-release.xml` (85 Members, Gesamt-Delta — fuer Schritt 2/3-Wiederverwendung)
- `manifest/scr507-prod-phase1.xml` (82 Members = cd1a10b-Bundle, Objekt ohne Override)
- `manifest/scr507-prod-phase3-object.xml` (nur Commission_Statement__c mit Override)
- `manifest/scr507-prod-phaseA-placement-core.xml` (fehlgeschlagen, als Befund dokumentiert)

### Optionenumfang fuer den User

1. **Einmalige Freigabe**: Phase 1 aus dem cd1a10b-Worktree deployen (Inhalt = strenges
   Vorfahren-Subset von master, 0 actionOverrides/0 tabSettings gemessen, loescht nichts —
   nur Neueinellungen), dann Platzierung + Objekt-Override von master. Guard bleibt unveraendert.
2. Guard fuer diesen Release vorruebig aussetzen — gleicher 3-Phasen-Ablauf.
3. Release verschieben.

Nach Phase 1 (irgendeine Option): Phase 2 = `manifest/scr508-placement.xml` (bewaehrtes
Test-Org-Manifest: 2 Tabs + FlexiPage + 5 PS), Phase 3 = `manifest/scr507-prod-phase3-object.xml`.
Beide von master. Danach S3 (PS-Zuweisung) + Read-backs.

## Org-Schritte nach dem Deploy

- [ ] **S3 PS-Zuweisung (Prod):** 5 PS × 2 Geschäftsnutzer (`devops-agent@cline.de`,
  `meerwais.osmani.3ecaf61ebe28@agentforce.com`) = **10** PermissionSetAssignment, via
  `sf org assign permset -n <PS> -b <user1> -b <user2> -o Prod-Org`, Read-back
  `SELECT Assignee.Username, PermissionSet.Name FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM507%'` → 10 Zeilen, 2 pro PS.
  Feld-Read-back durch eine echte Session (z. B. `Commission_Statement__c` abfragen).
- [ ] **S2 Scheduler:** `System.schedule` mit Cron `0 0 4 1 * ?` — **wartet auf User-Entscheidung**:
  Prod läuft in America/Los_Angeles, der Job würde 04:00 **LA**-Zeit (nicht Berliner Zeit) feuern.
  PO (24342/24361-Punkt 4): „vor Etablierung mit dem User klären, ob 04:00 LA-Zeit gewünscht ist."
- [ ] **S6** (zwei LWCs auf eine Experience-Page): nur wenn gefordert — für die Tab-Navigation
  nicht nötig (PO 24361-Punkt 5). Tabs + Record Page (actionOverrides org-default) liegen im Deploy.
- **Testklassen werden NIE in Prod gestartet** (Fixtures inserten User/PS/Lead — Haus-Befund
  505/506; git grep `insert new User|PermissionSetAssignment|new Lead` gegen origin/master
  trifft 7 SCRUM507-Klassen). Coverage-Evidenz = Drift Gate + Test-Org (49/49 Apex, E2E 2/2).

## Read-backs nach Deploy (PO 24361-Punkt 7)

- Tabs + FlexiPage via `sf org list metadata`
- alle 6 Objekte abfragbar
- PS-Zuweisungen (10 Zeilen)
- RecordPage erreichbar (actionOverrides View → Commission_Statement_RecordPage, org-default)

## Befunde / Fallstricke (dieser Lauf)

- `SELECT COUNT() c FROM ...` → MALFORMED_QUERY (Alias nach COUNT()); ohne Alias + `--json`
  `totalSize` lesen. Ein Failed-Query-JSON hat **kein** `result`-Key → nicht als „0 Zeilen" lesen.
- `sf org display --json`: Key heißt `org_id`-Struktur — Parsing vorher ansehen, nicht raten.
- Manifest-Generator-Fallstrick: `objects/<Obj>/<Obj>.object-meta.xml` = 3 Pfadteile, nicht 2 —
  CustomObject-Member sonst still verloren (isher passiert: 79 statt 85 Members).