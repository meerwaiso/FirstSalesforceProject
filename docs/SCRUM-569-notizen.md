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

- [ ] Failure-Meldung 564 (wortwuertlich):
- [ ] Failure-Meldung 410 (CPU-ms, wortwuertlich):
- [ ] Aktive Duplikatregeln (Name, Entity, Match-Felder, Aktion):
- [ ] CPU-Attribuierung 410 (Plattform-Matching / CustomerDuplicateService / Test-SOQL):
- [ ] Lauf-Ergebnis nach Fix 564:
- [ ] Lauf-Ergebnis nach Fix 410: