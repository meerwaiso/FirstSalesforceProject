# SCRUM-569 Notizen (Architect-Anfang, 2026-12-27)

- Baseline: origin/master `0d155f4`, Branch `feature/SCRUM-569-duplikatregeln-tests` (Worktree).
- `DuplicateRule` NICHT tooling-abfragbar in Test-Org: `sf data query -t` UND
  `sf api request rest /services/data/v62.0/tooling/query?q=...FROM+DuplicateRule`
  → `INVALID_TYPE: sObject type 'DuplicateRule' is not supported` (beide gemessen 2026-12-27).
  Regel-Konfiguration nur ueber Setup-UI (Duplikatregeln) oder Metadata-Retrieve lesen.
- 564-Hypothese (zu messen): nur `contactImmutable_correctionWorks` seedet zwei Accounts
  im Lauf ('SCR564IMM1 Kunde Hamburg' + 'SCR564IMM1X Kunde Hamburg', beide BillingCity=Hamburg)
  → fuzzy-name-match plausibel. Assertions der Methode nennen keine Account-Namen.
- 410: Job laeuft bereits in Test.startTest/stopTest; Dataset 300A/600C/400Case/300Opp
  ist AC7-Pflicht (nicht verkleinern). Fixture: FirstName='Kontakt', LastName='c<i>',
  Account 'SCRUM410 Akt <i>' — similarity-explode-Kandidat.
- CustomerDuplicateService (SCRUM-497): max. 3 Kandidaten-SOQL pro Aufruf,
  MAX_CANDIDATES-Cap, wirft nie — CPU-Attribuierung im Debug-Log BEWEISEN, nicht annehmen.
- Test-Org: nur EIN breiter Apex-Lauf gleichzeitig; iterieren mit RunSpecifiedTests
  `--tests SCRUM564ImmutabilityTest,SCRUM410CustomerTransferTest`.

## Messwerte (Developer fuellt hier)

- [x] Failure-Meldung 564 (wortwuertlich):
  `System.DmlException: Insert failed. First exception on row 0; first error: DUPLICATES_DETECTED,
  Use one of these records?: []` — `Class.SCRUM564ImmutabilityTest.seedApproved: line 75, column 1` /
  `contactImmutable_correctionWorks: line 126, column 1`.
- [x] Failure-Meldung 410 (CPU-ms, wortwuertlich):
  `System.LimitException: Apex CPU time limit exceeded`, zuletzt Run `707WU00001d8j1i`
  (27.12.2026 12:06 UTC), bulk-Methode Fail 34716 ms; Stacks ueber die Läufe hinweg:
  `OpenOpportunityRollupHandler.accountIds:67`, `OpportunityRiskService.stageOrder:173`,
  `DecisionMakerService.computeFlags:143`, `SLAService.estimateDeadline:244`.
- [x] Aktive Duplikatregeln (Metadata-Retrieve, 27.12.2026): Standard Account Duplicate Rule
  (isActive, Alert+Report on Insert, Match: Standard_Account_Match_Rule_v1_0),
  Standard Contact Duplicate Rule (isActive, Alert+Report, Match: Standard_Contact_Match_Rule_v1_1
  + Lead-Cross-Object), Standard Lead Duplicate Rule (isActive, Alert+Report);
  2 Cross-Object-Regeln (Contacts<->Leads) inaktiv.
- [x] CPU-Attribuierung 410 (Phase-Marker via Limits.getCpuTime(), Run `707WU00001d86rb`,
  Log `07LWU00000R5N4V2AV`): t0=0 → accounts-end 2318 ms → contacts-end 5867 ms (Δ3549)
  → cases-end 14703 ms (Δ8836, Limit überschritten) → Crash im Opp-Insert.
  Within cases-Phase: CaseSLATrigger BeforeInsert dominiert. Passing run zeigte
  seed-done=14172 ms bei Pass → erzwungene Obergrenze lag zwischen ~14.2 s und ~15.1 s.
  STAND: Der Nutzer hat am 27.12.2026 entschieden, die weitere Analyse einzustellen
  und das Dataset zu verkleinern (siehe unten).
- [x] Lauf-Ergebnis nach Fix 564: 4/4 Passed (Deploy + Run, 27.12.2026), Commit `ff74da9`.
- [x] Lauf-Ergebnis nach Fix 410: 5/5 Läufe Passed 8/8 (bulk 38882/42694/41767/43005/33622 ms),
  27.12.2026, nach Deploy `0AfWU00000eH0Kj0AK`.

## Nutzer-Entscheid 27.12.2026 (ersetzt AC7-Zahlen fuer diesen Test)

- Dataset der Bulk-Methode verkleinert: 210 Accounts / 210 Kontakte (1 pro Account) /
  210 offene Cases / 210 offene Opps; geschlossene Cases und Opps je 5.
  Jede Sorte > 200, damit der Job weiter mehrere Batches verarbeitet.
- Ersetzt die AC7-Zahlen (300/600/400/300) NUR fuer SCRUM410CustomerTransferTest.
- Alle Assertions bleiben inhaltlich gleich (pruefen dieselben Sachverhalte, nur neue Zahlen).
- Duplikatregeln bleiben aktiv; keine Produktcode-Aenderung; eindeutige Namenspools bleiben.