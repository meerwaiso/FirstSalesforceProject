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

- [ ] **Deploy:** `sf project deploy start --manifest manifest/scr506-prod-release.xml -o Prod-Org --test-level NoTestRun`
- [ ] **S1 PS-Zuweisung + Read-back:** drei PS an die zwei Geschäftsnutzer,
      `sf org assign permset -n <PS> -b <Username> -o Prod-Org` (nie ohne `-o Prod-Org` —
      sonst landet es ohne Fehlermeldung in Test-Org), Read-back
      `PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM506%'` → 6 Zeilen,
      plus ein Feld-Read-back durch eine echte Session.
- [ ] **S2 Regelrecord (der Decision-Maker-Rule-Eintrag):** genau EIN Record
      (`Decision_Maker_Rule__c`, Singleton-Guard per Apex-addError), Schwellwert +
      Start-Stage. In Test-Org hat der Tester 250000 / Negotiation/Review verwendet.
      After-Trigger `DecisionMakerRuleTrigger` recomputed alle offenen Deals sofort (AC5).
      Read-back: Record-Anzahl == 1.
- [ ] **S3 Backfill:** `Database.executeBatch(new DecisionMakerBackfillBatch());` —
      AsyncApexJob (Tooling) Completed / 0 Errors. Danach SHOULD-vs-DID-Read-back
      (house 449/505: eigene Python-Nachrechnung über alle offenen Opportunities).
- [ ] **Testklassen NIE in Prod ausgeführt** (s. Manifest-Kommentar).

## Befunde / Fallstricke dieser Session

- `sf data query` verweigert `COUNT()` **innerhalb** einer `GROUP BY`-Abfrage
  (`SELECT StageName, COUNT() … GROUP BY StageName` → `unexpected token: 'COUNT()'`).
  Verteilung stattdessen über eine Zeilen-Abfrage + `Counter` in Python gemessen.
- `sf data query --json` gibt bei `SELECT COUNT()` die Zahl in `result.totalSize`,
  nicht in `records` — und `-r csv` druckt für `COUNT()` gar nichts.
- Prod-Zeitzone ist America/Los_Angeles (Test-Org Europe/Berlin) — für jeden Cron-/
  Zeitfenster-Vergleich relevant (505-Befund).