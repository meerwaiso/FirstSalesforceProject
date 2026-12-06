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

## Deploy — 2026-12-06: ERFOLGREICH (3 Phasen nach User-Freigabe „Option 1")

**User-Entscheidung 06.12.:** Option 1 — einmalige Freigabe, Phase 1 aus dem cd1a10b-Worktree; Guard bleibt fuer alles andere aktiv. Umgesetzt als temporäre, markierte Ausnahme im Hook `prod-deploy-from-master.py` (Backup + sha256 `57b87ef7…` vorher Aufgenommen; nach Phase 1 **byte-identisch wiederhergestellt** — `sha256sum -c` OK; Blockier-Verhalten erneut nachgewiesen: Deploy-Versuch aus wt-507-p1 wieder „Blocked").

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

### Lauf 3 (Phase 1, master-Worktree, falscher Ansatz): 0Afg500000HWTOTCA5 — Failed

Phase1-Manifest aus dem **master**-Worktree gefahren → gleiche Override-Fehlermeldung: das
Manifest listet nur Member, die **Quelldateien kommen aus dem Arbeitsbaum** — auf master hat
das Objekt immer die actionOverrides. Bestaetigt: Phase 1 geht nur aus dem cd1a10b-Baum.

### Lauf 4 (Phase 1, cd1a10b-Worktree, mit Generator-Bug): Failed — 5 PS „not found in zip"

Ursache: Off-by-one im Manifest-Generator (`p[14:]` statt `p[15:]` fuer „permissionsets/") →
Member-Namen mit fuehrendem Schraegstrich (`/SCRUM507_…`). **Derselbe Bug traf auch
`scr507-prod-release.xml`** (5 PS + 1 FlexiPage geslashet) — erklaert zugleich Lauf 1:
FlexiPage/PS waren dort ungültige Member und wurden deshalb ueberhaupt nicht verarbeitet.
Fix: Commit **850f036** (`<members>/…` → `<members>…`), alle 5 Manifeste afterwards mit
Member-zu-Datei-Check verifiziert (85/82/1/3/8 Members, 0 slashed, 0 missing).

### Lauf 5 (Phase 1, cd1a10b, korrigiert): **Succeeded 82/82, 0 Fehler**

Deploy **0Afg500000HWUHJCA5**, completed 2026-12-06T14:04:33Z (erster Erfolgslauf hatte
keine ID festgehalten — Output per `tail` abgeschnitten; Idempotenter Neulauf als Nachweis
gefahr, gleicher Inhalt). Read-backs: Objekt existiert (10 Felder), 5 PS, 19 Klassen
(10 Commission* + 8 SCRUM507* + OpportunityCommissionHandler), 42 Felder, 7 Trigger,
2 LWC, ListView. **Hook nach Phase 1 sofort byte-identisch wiederhergestellt.**

### Lauf 6 (Phase 2, master, `manifest/scr508-placement.xml`): **Succeeded 8/8**

Deploy **0Afg500000HWUnZCAX**, Start 14:23:07Z. Bemerkung: als Pending ~15 min blockiert —
Grund: der versehentlich gestartete Validate (siehe Incident) hielt den Metadata-Slot;
CLI-seitig 600s-Timeout (Exit 130) war **nicht** der Job-Status. Report-Polling weiterfuehrend.

### Lauf 7 (Phase 3, master, `manifest/scr507-prod-phase3-object.xml`): **Succeeded 9/9**

Deploy **0Afg500000HWWarCAH**, completed 14:23:37Z. Override im Org bestaetigt per
Retrieve+Grep: `View → Commission_Statement_RecordPage, Large, Flexipage,
skipRecordTypeSelect false` (Default-Fallbacks View/Default + View/Small bleiben).

### S3 (PS-Zuweisung Prod): **10/10 Zeilen**

`sf org assign permset` (5 PS × 2 Geschaeftsnutzer, immer explizit `-o Prod-Org`).
Read-back `PermissionSetAssignment WHERE Name LIKE 'SCRUM507%'` → **10 Zeilen, 2 pro PS**
(devops-agent@cline.de + meerwais.osmani.3ecaf61ebe28@agentforce.com).

### Read-backs nach Deploy (PO 24361-Punkt 7, alle gemessen)

- Tabs: `Commission_Finance_Overview` 01rg500000hQN8QAAW, `Commission_Statement__c` 01rg500000hQN8RAAW ✓
- FlexiPage: `Commission_Statement_RecordPage` 0M0g50000075JpBCAU ✓
- Alle 6 Objekte abfragbar (COUNT() je Objekt OK) ✓
- Feld-Read-back durch echte Session: `Opportunity` mit `Commission_Issue_Reason__c`,
  `Commission_Product_Family__c` → 1 Zeile, keine FLS-Fehler (CLI-User haelt alle 5 PS) ✓
- actionOverrides org-default (s. Lauf 7) ✓
- Record-Zaehler vor S3: alle 6 Commission-Objekte 0, PSA SCRUM507 0, Leads heute 0 —
  kein Rueckstand aus den fehlgeschlagenen Laeufen ✓

### Incident: versehentliches `deploy validate` (RunLocalTests) auf Prod

Beim Hook-Wiederherstellen (1 Kommando: restore + Block-Test) lief der Check noch gegen den
gepatchten Hook → `sf project deploy validate --manifest phase1 -o Prod-Org` wurde
**tatsaechlich eingereicht** (CLI 120s-Timeout, Server-Job lief weiter; hielt den
Metadata-Slot, erklaert die Phase-2-Pending-Zeit). Folgen gemessen: **ApexTestRunResult = 0
Zeilen** (keine Test-Laeufe Aufgezeichnet), keine Daten-Rueckstaende (alle Zaehler 0 vor S3),
Deploy-Ablauf dadurch nur verzoegert. Lehrstueck: Hook-Aenderung und Folgekommando nie in
dasselbe Terminal-Kommando legen; Block-Test separat und mit harmlosem Manifest.

## Org-Schritte nach dem Deploy

- [x] **S3 PS-Zuweisung (Prod): erledigt 06.12.** — 10/10 Zeilen (5 PS × 2 Geschaeftsnutzer),
      Read-back je PS = 2 (s. Abschnitt S3 oben).
- [ ] **S2 Scheduler:** `System.schedule` mit Cron `0 0 4 1 * ?` — **wartet auf User-Bestätigung**.
      Architect-Urteil (Kommentar 24364): Cron in Prod unverändert etablieren (Org-Zeitzone
      America/Los_Angeles → feuert 1. um 04:00 LA = 12:00–14:00 deutsche Zeit, immer am selben
      Kalendertag; auf deutsche 04:00 umgerechnet driftet sie in den Umstell-Fenstern ±1 h)
      und im Release-Report die effektive deutsche Zeit vermerken. Ein «Ja» des Users genuegt.
- [ ] **S6** (zwei LWCs auf eine Experience-Page): nur wenn gefordert — fuer die Tab-Navigation
      nicht noetig (PO 24361-Punkt 5). Tabs + Record Page (actionOverrides org-default) liegen im Deploy.
- **Testklassen wurden NICHT in Prod gestartet** (Fixtures inserten User/PS/Lead-Fixtures — Haus-Befund
  505/506). Coverage-Evidenz = CI Drift Gate (gruen auf 367b863) + Test-Org (49/49 Apex, E2E 2/2).

## Read-backs nach Deploy (PO 24361-Punkt 7)

→ erledigt, alle vier Punkte mit IDs gemessen: Abschnitt „Read-backs nach Deploy" unter „Deploy".

## Befunde / Fallstricke (dieser Lauf)

- **Manifest-Member-Niemals hart slicesen:** `p[14:]`/`p[10:]` statt `p[len("permissionsets/"):]`
  → fuehrende Schraegstriche in 11 Member-Namen (2 Manifeste). Der Disk-Check fierte durch,
  weil `permissionsets//NAME` auf Linux existiert; der Zip-Build nicht. Regel: Member-Namen
  immer mit `len(präfix)` schneiden und den Generator gegen EIN bekanntes Element einzeln
  verifizieren, bevor das Manifest deployed.
- **Deploy-Output nie per `tail` abschneiden, wenn die Deploy-ID gebraucht wird** — ID steht
  oben im Output. Immer `> log 2>&1` + grep.
- **Hook-Änderung und Folgekommando nie in dasselbe Terminal-Kommando legen** (der Check laeuft
  VOR dem Kommando — im selben Kommando restored, war der Hook noch deaktiviert; Folge:
  versehentliches Prod-Validate, siehe Incident).
- `SELECT COUNT() c FROM ...` → MALFORMED_QUERY (Alias nach COUNT()); ohne Alias + `--json`
  `totalSize` lesen. Ein Failed-Query-JSON hat **kein** `result`-Key → nicht als „0 Zeilen" lesen.
- `sf org display --json`: Key heißt `org_id`-Struktur — Parsing vorher ansehen, nicht raten.
- Manifest-Generator-Fallstrick: `objects/<Obj>/<Obj>.object-meta.xml` = 3 Pfadteile, nicht 2 —
  CustomObject-Member sonst still verloren (isher passiert: 79 statt 85 Members).
- Ein `deploy start`, dessen CLI per Timeout stirbt (Exit 130), sagt nichts ueber den
  Server-Job: Report per Deploy-ID weiter pollen (Phase 2 war „Pending", weil ein
  laufender Validate den Slot hielt — nicht weil der Deploy fehlschlug).