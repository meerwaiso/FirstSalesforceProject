# SCRUM-506 — Prod-Release Notizen (DevOps)

Zweigtabelle für den DevOps-Agent; wird am Ticket-Ende mit committet.
Authoritative Build-Spec: `docs/SCRUM-506-design.md` (Architect). Org-Schritte S1–S4:
Design Zeile 151–154. House-Präzedenz für den Prod-Release-Ablauf:
`docs/SCRUM-505-notizen-devops-release.md`.

## Merge (Gate-Nachweise, alle gegen die Target-Systeme gelesen)

- PR #235, Branch `feature/SCRUM-506-decision-maker`, Head `db1f3ad`.
- **Squash-Merge `8321faa` auf master** (`gh pr merge 235 --squash --match-head-commit db1f3ad…`).
- CI Run **47549637158**, `head_sha = db1f3ad3a5a65197e502e09ee5c86251107673a3` (identisch zum
  gemergten Head), `conclusion: success`, **5/5 Checks `pass`** — darunter
  `Prod-Org Drift Gate` (20 m 17 s, ein echter Lauf, kein Skip) und
  `Metadata, Apex & Session Smoke` (4 m 0 s).
- Approval: Architect **APPROVED** auf Head `fd11725` (Jira Kommentar 24320 + GitHub-Review am PR).
  Delta `fd11725..db1f3ad` = `git diff --name-status` → **nur** `A docs/SCRUM-506-notizen-tester.md`
  und `A tests/e2e/SCRUM-506-decision-maker.spec.ts` (Tester-Artefakte, `merge-base --is-ancestor` = YES).
  Damit trägt die Approval den Merge-Head (Haus-Regel: Test-/Doku-Delta only).
- `reviewDecision` ist leer — erwartetes Verhalten bei Self-Review im geteilten Account
  (Skill `pr-merge-approval-gate`); die Approval steht als Jira-Kommentar und GitHub-Review im Record.
- Testverdict auf Record: Tester-Sign-off Jira **24322** (Apex 16/16 Run `707WU00001Yb6xo`;
  E2E 9/9 zweimal, Commit `202453b`).
- Ticket-Status beim Merge: **Deployment**, Assignee **devops-agent** (beides read-back) —
  die Merge-Bedingung ist erfüllt.
- Nachweis, dass der Squash den gemessenen Head trägt:
  `git diff --name-only db1f3ad master` → **LEER** (byte-identisch zum CI-geprüften Baum);
  `git diff --name-only 2a04ab0 master | wc -l` → **35** = PR `changedFiles` 35.
- Lokaler master-Ref ohne Tree-Wechsel synchronisiert: `git fetch origin master:master` → `8321faa`.

## Release-Manifest

`manifest/scr506-prod-release.xml`: exakt der force-app-Delta des Squashes
(`2a04ab0..8321faa -- force-app` = **28 Dateien → 20 Members**). Member-Forms aus
`scr506-phase1-core.xml` / `scr506-phase2-report.xml`; Report-Member mit Ordnerpräfix
`Sales/Chancen_Ohne_Decision_Maker` (House-Form 418/464/505).

Alle 20 Members wurden **einzeln gegen die Quelldatei auf Disk** geprüft
(`[ -f … ]` über alle 20 Pfade → 0 MISSING), damit „named in manifest but missing on disk"
bereits hier ausscheidet und nicht im Deploy-Report.

20 Members: 1 CustomObject, 5 CustomField (2 auf `Decision_Maker_Rule__c`, 3 auf `Opportunity`),
1 ValidationRule, 3 PermissionSet, 1 Layout, 1 Report, 5 ApexClass, 3 ApexTrigger.

## Prod-Baseline (vor Deploy, gemessen 2026-12-05 gegen Prod-Org `00Dg500000DkTtzEAF`)

- Opportunities gesamt **31**, offen (`IsClosed=false`) **13**.
- Offene nach Stage: Id. Decision Makers 3 · Negotiation/Review 2 · Proposal/Price Quote 2 ·
  Value Proposition 2 · Needs Analysis 1 · Perception Analysis 1 · Prospecting 1 · Qualification 1.
- Offene mit `Amount >= 250000`: **4** — United Oil Plant Standby Generators (675000,
  Needs Analysis), United Oil Installations (270000, Negotiation/Review),
  United Oil Refinery Generators (270000, Proposal/Price Quote),
  Grand Hotels Guest Portable Generators (250000, Value Proposition).
  `>= 100000`: 8 · `>= 500000`: 1 · `Amount=null` offen: **0**.
- `OpportunityContactRole` mit `Role='Decision Maker'`: **0** · mit `'Economic Decision Maker'`: **0**.
  → Erwartung nach S3-Backfill: `Has_Decision_Maker__c=true` == **0** (Attributionsregel AC9),
  `Is_Decision_Maker_Missing__c=true` == **4** (offen ∧ ≥ Schwellwert 250000 ∧ kein DM-OCR),
  `Decision_Maker_Names__c` == überall null/leer.
- SCRUM-506-Komponenten in Prod: **0** PermissionSets (`PermissionSet WHERE Name LIKE 'SCRUM506%'`
  → totalSize 0), `sf sobject describe -s Decision_Maker_Rule__c` → Fehler (Objekt existiert nicht),
  `sf sobject describe -s Opportunity` → keine der drei Felder mit `Decision_Maker` im Namen.
  Sauberer Erstartpunkt, keine Drift-Reste.
- Aktive User in Prod: **9**, davon **2 Geschäftsnutzer** — `devops-agent@cline.de` (CLI) und
  `meerwais.osmani.3ecaf61ebe28@agentforce.com` (Human-Account @user). Die übrigen 7 sind
  System-/Integrations-User (`integration@`, `autoproc@`, `cloud@`, `automatedclean@`,
  `insightssecurity@`, `chatty.…@chatter`, `epic.b2c4330b9cb1@orgfarm`) ohne Geschäftsnutzung
  → PS-Zuweisungsziele gemäß Design S4: die zwei Geschäftsnutzer (505-Zeilen-Erwartung: 3 PS × 2 = **6**).

## Org-Schritte S1–S4 in Prod (Design Zeile 154; Reihenfolge Deploy → S1 → S2 → S3)

Ausgeführt und read-back-bestätigt am 2026-12-05 (Prod-Zeitstempel UTC).
Gate-Freigabe: Ticket in **„Release"**, Assignee **devops-agent** (beides read-back).

- [x] **Deploy:** Job `0Afg500000HVLUbCAP` — **Succeeded, 20/20 Komponenten, 0 Fehler**
      (`sf project deploy start --manifest manifest/scr506-prod-release.xml -o Prod-Org --test-level NoTestRun`).
  - **Pre-Deploy-Validierung — zwei Belege, der scoped Validate ließ nur externe Tests rot:**
    1. CI **Prod-Org Drift Gate** grün auf identischem Inhalt: Run 47549637158, Head `db1f3ad`,
       `validate --source-dir force-app -o Prod-Org --test-level RunLocalTests` — Superset dieses
       Bundles, alle Tests pass. `force-app` ist seitdem **unverändert** bis zum Release-Head
       (`git diff --name-only db1f3ad <head> -- force-app` → leer); meine Commits betreffen nur
       `manifest/`, `docs/`, `tests/e2e/scratch/`.
    2. Scoped Validate `0Afg500000HVKrtCAH` (RunRelevantTests): `FailedValidationError` mit
       **0 Komponenten-Fehlern**, nur Test-Fehlern — die Haus-Interpretation in
       `.github/workflows/ci.yml` (Kommentar „A FailedValidationError whose message lists only
       failing TESTS is a readable result … every component resolved, the test phase failed")
       wertet genau diese Form als aufgelöst. Die sechs roten Methoden sind ausschließlich extern
       (s. „Befund"), **keine nennt ein SCRUM-506-Artefakt** (Grep über die komplette
       Fehlermeldung: 0 Treffer für 506 / DecisionMaker / Decision_Maker).
- [x] **S1 PS-Zuweisung:** alle drei PS (`SCRUM506_DecisionMaker_Read`, `_Rule`, `_Write`) via
      `sf org assign permset -n <PS> -b devops-agent@cline.de -b meerwais.osmani.3ecaf61ebe28@agentforce.com -o Prod-Org`.
      Read-back `PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM506%'` → **6 Zeilen**
      (3 PS × 2 Nutzer), per PS gezählt: Read 2, Rule 2, Write 2.
      **Feld-Read-back durch eine echte Session** (FLS erzwungen, CLI-User hält jetzt die Read-PS):
      `SELECT Id, Name, Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c FROM Opportunity LIMIT 1`
      → OK: `Dickenson Mobile Generators` | false / null / false.
- [x] **S2 Regelrecord:** `tests/e2e/scratch/SCRUM506_SeedRule.apex` (idempotent, Singleton-Check
      vor dem Insert) — success, Debug `S2 INSERTED=1`, `S2 POST-COUNT=1`,
      Record `a0Fg5000009zYUDEA2`, `threshold=250000.00`, `stage=Negotiation/Review`.
      Der After-Trigger feuerte in derselben Transaktion (`DecisionMakerRuleTrigger … event AfterInsert`,
      im Debug-Log sichtbar) und recomputed alle offenen Deals — AC5 ohne IT/Deploy.
- [x] **S3 Backfill:** `tests/e2e/scratch/SCRUM506_RunBackfill.apex` → `Database.executeBatch(new DecisionMakerBackfillBatch());`
      AsyncApexJob (Tooling) `707g5000019XPlmAAG` **Completed, 1/1 JobItems, 0 Errors** (19:01:36 UTC).
      SHOULD-vs-DID-Read-back (eigene Python-Nachrechnung über alle 31 Opportunities mit
      Service-Semantik: `dm` = ≥1 OCR mit Role 'Decision Maker'; `has` = dm ∧ nicht geschlossen;
      `missing` = offen ∧ Amount ≥ Schwellwert ∧ nicht dm; geschlossene Deals immer false/blank):
      - **DID:** Has=true **0**, Missing=true **4**, Names nicht leer **0** · **SHOULD:** 0 / 4 · **Mismatches: 0.**
      - **AC10-Verstoß: 0** (kein geschlossener Deal trägt ein Flag).
      - Die 4 markierten Deals: United Oil Plant Standby Generators (675000, Needs Analysis),
        United Oil Refinery Generators (270000, Proposal/Price Quote), United Oil Installations
        (270000, Negotiation/Review), Grand Hotels Guest Portable Generators (250000, Value Proposition).
      - Independent count „offen ≥ 250000 ohne DM-OCR" = **4** == DID.
- [x] **Komponenten in Prod verifiziert (nach Deploy, eigene Reads):** Report
      `Chancen_Ohne_Decision_Maker` = `00Og5000009MB4TEAW` im Ordner Sales; alle drei Trigger
      `Active` (api 67); alle fünf ApexClass vorhanden; `Decision_Maker_Rule__c` describable
      (Label „Decision-Maker-Regel"); alle drei Opportunity-Felder im describe PRESENT.
- [x] **Testklassen NIE in Prod ausgeführt:** `SCRUM506_DecisionMakerTest` / `_FlsTest` inserten
      User + PermissionSetAssignment als runAs-Fixtures — ein Prod-Run würde sie dauerhaft
      persistieren (house-Befund 505). Sie sind mit deployed (Drift-Schluss); Coverage-Nachweis
      aus CI (Drift Gate RunLocalTests grün auf `db1f3ad`) und Test-Org (16/16, Run `707WU00001Yb6xo`).

## Befund: externe Test-Fehlschläge im Prod-Validierungskontext (NICHT SCRUM-506, nicht blockierend)

Der scoped Validate `0Afg500000HVKrtCAH` listet **sechs** externe Test-Methoden rot — dieselben
sechs, die SCRUM-505 am selben Tag dokumentiert hat:

- **Auf der geprüften Known-Red-Liste** (`ci/prod-known-test-failures.txt`, Ticket SCRUM-500):
  `SCRUM388AccountReactivationTest.ac7_multiChunk_1000Accounts_processedAndCorrectedSummation`
  (Apex CPU time limit exceeded) und
  `SCRUM441RueckrufwunschInsert2000Test.ac3_saveResult2000_oneTaskPerRecord_measuredChunking`
  (Query-Zähl-Assert: 62 beobachtet vs. ≤6 erwartet).
- **Vier weitere** scheitern an `No such column` auf `Account.Contacts_Without_Mark__c`
  (`SCRUM410CustomerTransferTest` ×3, via `SCRUM453ContactLeftHandler.recompute:133` /
  `ContactLeftGuardTrigger:32`) bzw. `Opportunity.Followup_Required__c`
  (`SCRUM449OpportunityRiskTest.ac7_closedLost_cleared`, via
  `FollowupMonitoringHandler.recalculate:115` / `OpportunityFollowupMonitorTrigger:10`).
  **Beide Felder wurden in dieser Session gegen Prod als existierend bestätigt**
  (`sf sobject describe -o Prod-Org`: EXISTS / EXISTS) — es ist also der im `ci.yml`-Kommentar
  dokumentierte Kontext (`ursache()`: „new field not visible to the test user yet — permission
  sets are assigned at release"), kein fehlendes Feld und kein Defekt dieses Releases.

**Keine der sechs Methoden nennt ein SCRUM-506-Artefakt**, und die Komponentenphase des Validates
lief ohne jeden Komponenten-Fehler. Eine Aufnahme der vier in die Known-Red-Liste wäre eine eigene,
Review begründende Entscheidung (die Liste verlangt: „add it in its own PR, name the ticket") und
geht über dieses Ticket hinaus — benannt hier, damit PO/User sie routen können.

## Befunde / Fallstricke dieser Session (ergänzt nach dem Release)

- **`sf data query` liefert bei einer FEHLGESCHLAGENEN Abfrage gültiges JSON** — mit
  `name`/`message`/`exitCode`, aber **ohne** `result`-Key. Ein Helper, der nur auf
  `result.records` zugreift, liest das als „0 Zeilen" und erzeugt daraus ein sauberes
  „0 mismatches"-Verdict aus einer kaputten Abfrage. Gemessen: mein Read-back-Skript meldete
  `opportunities read: 0` und `mismatches: 0`, während die Org 31 Opportunities hatte.
  Ursache war ein eigener Tippfehler (`IsConverted` ist ein Lead-, kein Opportunity-Feld).
  Zwei Regeln daraus: (a) auf das **Fehlen** des `result`-Keys abbrechen, nicht auf leere Records;
  (b) `0 Zeilen` ist nie ein Ergebnis, sondern immer erst einmal ein Befund — abbrechen und
  nachmessen.
- `sf data query … -r json` **neben** `--json` leert das Ergebnis (0 Records, Exit 0). Nur eines
  von beiden verwenden.
- `SELECT StageName, COUNT() FROM … GROUP BY StageName` wird abgelehnt (`unexpected token: 'COUNT()'`).
  Verteilung über eine Zeilen-Abfrage + `Counter` in Python messen.
- `sf data query -t` (Tooling) filtert **nicht** zuverlässig über eine Relationship
  (`WHERE ApexClass.Name = '…'` → 0 Zeilen, obwohl die Zeilen existieren). Ohne Filter listen und
  in Python selektieren.
- `sf apex run --file --json` gibt `result.logs` **zeichenweise** zurück, wenn die Datei
  Kommentare mit Umlauten enthält — 70k Zeichen Output für eine 15-Zeilen-Datei. Debug-Zeilen
  immer über `grep`/Python filtern statt den Raw-Output zu lesen.
- Prod-Zeitzone ist America/Los_Angeles (Test-Org Europe/Berlin) — für jeden Cron-/
  Zeitfenster-Vergleich relevant (505-Befund). Hier nicht betroffen (kein Scheduler, ADR-9).

## Ergebnis

**Prod-Release SCRUM-506 am 2026-12-05 erfolgreich.** Deploy `0Afg500000HVLUbCAP` (20/20, 0 Fehler)
auf Prod-Org (`00Dg500000DkTtzEAF`, devops-agent@cline.de); alle Org-Schritte S1–S3
read-back-bestätigt (6/6 PS-Zuweisungen, Feld-Read-back durch echte Session, Regelrecord 1/1,
Backfill Completed/0 Errors, SHOULD==DID mit 0 Mismatches, 0 AC10-Verstöße). Feature ist live:
Config-Objekt, drei Opportunity-Indikatoren, drei PS, drei Trigger, Service/Queueable/Batch,
Layout, Report `Sales/Chancen_Ohne_Decision_Maker`. Release-Tag
`release/2026-12-05-SCRUM-506`.