# SCRUM-510 Notizen (Developer) — org-only LeadOwnerTakeover-Klassen entfernt

Stand: 2026-12-07. Ticket: Test-Org von defekten org-only Klassen befreien,
damit RunLocalTests/Voll-Source-Validierungen wieder gruen laufen.

## Befund (Ausgangslage)
- Test-Org enthaelt zwei NIE im Repo committete Klassen (org-only Drift):
  LeadOwnerTakeoverBatch (01pWU00000TqjErYAJ) + LeadOwnerTakeoverScheduler
  (01pWU00000TqjEsYAJ), beide LastModified 2026-11-29T16:27:40Z.
- Batch Zeile 68 referenziert LeadOwnerDistributionConfig.LOOKBACK_CALENDAR_DAYS —
  Konstante existiert nirgends (Repo-Historie leer: git log --all; Org: keine Quelle).
- Folge: Compile-Fehler → Kaskade "Dependent class is invalid" → 190/190 Tests rot
  in jeder RunLocalTests/Voll-Source-Validierung (Beleg: Validate 0AfWU00000dj7Bl0AI,
  877 Komponenten, 190 Test-Fehler, 0 Component-Fehler).

## Diagnose zum Schedule (vor der Loeschung)
- CronTrigger ist in dieser Org NICHT per Tooling-SOQL querybar
  ("sObject type 'CronTrigger' is not supported") — House-Note bestaetigt.
- AsyncApexJob JobType=ScheduledApex fuer den Scheduler: GENAU EINE Zeile
  (707WU00001XKGBVYA5, CreatedDate 2026-11-29T16:45:13Z, Status Failed,
  ExtendedStatus = exakt unser Compile-Fehler). retention reicht Monate zurueck
  (Sept/Okt-Zeilen anderer Scheduler sichtbar) → EINMALIGes Feuer am 29.11.,
  kein aktives Nacht-Schedule.
- ABER: "sf project delete source" verweigerte die Loeschung mit
  "This Schedulable class is in use - Cron Trigger IDs: 08eWU00000vZfvi"
  → der Loesch-Fehler ist die AUTHENTISCHE Quelle fuer die Trigger-ID
  (CronTrigger-SOQL geht nicht).
- Fix: System.abortJob('08eWU00000vZfvi') via sf apex run → EXECUTION_FINISHED,
  danach Delete erfolgreich.

## Durchfuehrung
1. Backup: Worktree scr510-wt, Branch backup/SCRUM-510-leadowner-takeover
   (von origin/master), Retrieve beider Klassen (1:1 Org-Stand), Commit + Push.
2. System.abortJob('08eWU00000vZfvi').
3. sf project delete source -m ApexClass:LeadOwnerTakeoverBatch
   -m ApexClass:LeadOwnerTakeoverScheduler -r --target-org Test-Org → Succeeded.
4. Readback: SELECT Id,Name FROM ApexClass WHERE Name LIKE '%LeadOwnerTakeover%'
   → 0 Records.

## Test-Budget (vor dem Verifikationlauf)
- Org: 152 Testklassen → Budget-Cap max(500, 10*152) = 1520.
- Verbrauch 24h: 503 ApexTestQueueItem-Zeilen → Platz fuer einen breiten Lauf
  (RunLocalTests ~190 Zeilen → 693/1520).

## Verifikation (Ergebnis)
- Breiter RunLocalTests-Lauf NACH der Loeschung: Run 707WU00001YvLw7
  (Start 2026-12-07T08:46:06Z, 24.4 min): **817 Tests, 810 Passed, 7 Failed (99 %)**.
- Die 190er-Kaskade ist WEG. Keiner der 7 Failure-Texte referenziert
  LeadOwnerTakeover* — sie sind vorbestehend und gehoeren in andere Ticket-Domaenen:
  - SCRUM388.ac7 (CPU-Limit) + SCRUM441.ac3 (Query-Count): bereits als Known-Reds
    aus SCRUM-500 in ci/prod-known-test-failures.txt gelistet.
  - SCRUM410.ac1 x2: "No such column 'Contacts_Without_Mark__c' on Account" aus
    ContactLeftGuardTrigger — ABER das Feld existiert in Repo UND Org (describe: True)
    → klassischer FLS-Falle-Fall ("No such column" ist nie Beweis fuer Abwesenheit),
    kein 510-Thema.
  - SCRUM410.ac2/ac3/ac4/ac6/ac7: CPU-Limit (CustomerDuplicateService).
  - SCRUM449.ac7: "No such column 'Followup_...'" aus OpportunityFollowupMonitorTrigger
    — Followup_Required__c/Followup_Status__c existieren in der Org → gleiche Einordnung.
  - SCRUM434Probe.openCaseInRunAs: Validation-Rule "Kundansatisfaction" blockt das
    Probe-Update → Test-Artefakt-Thema.
- Fazit 510: RunLocalTests/Voll-Source-Validierung ist wieder LAUFFAEHIG (99 %);
  die Ticket-Ziel-Kaskade ist beseitigt. Die 7 Rest-Rots sind Befunde fuer den
  Uebergabe-Kommentar (Architect/User entscheidet ueb eventuelle Bugs).
