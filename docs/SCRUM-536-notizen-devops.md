# SCRUM-536 — DevOps-Notizen (Prod-Release)

Ticket: Spalte Release, Assignee devops-agent (Gate erfüllt), PO-Handoff 24709.
Merge: PR #269 squash, Merge-Commit `dba7b29`, Head `ccda8a6`, CI-Run 50004795849 5/5 success.
Worktree: `~/.hermes/profiles/devops-agent/cache/scratch/wt-536-prod` (detached, frisch von origin/master).

## Prod-Pre-Check (gemessen 2026-12-17, vor erstem Deploy)
- Live in Prod: ApexClass LeadOwnerDistributionConfig/Handler/Service; Field Lead.Owner_Distribution__c (FieldDefinition 1 Zeile).
- NICHT in Prod (0 Zeilen): SalesRegionAssignment__c.Countries__c, LeadRedistributionBatch/Scheduler, SCRUM536*-Tests (4), Queue SalesOps_Fallback.
- PS SCRUM487_Config_Read/Set/Trace_System existieren UND sind assigniert (je @user + devops-agent@cline.de) → Zuweisungen bleiben beim PS-Update erhalten; Read-Back nach Deploy.

## Manifest-Lücke (Befund + User-Correction)
- `manifest/scr536-full.xml` (committed vom Developer) enthielt nur 11 ApexClass-Member; PR #269 hatte ABER auch SCRUM386LeadDuplicateTest, SCRUM453ContactLeftTest, SCRUM476CompanySizeTest angepasst (ConvertLead-Pfad, setOwnerId-Fixes).
- Folge im Prod-Validate (RunRelevantTests): 13 ConvertLead-Failures — Prod liefen die ALTEN Testklassen gegen den NEUEN Distributions-Code.
- Fix: die 3 Klassen in scr536-full.xml ergänzt (Commit s. u.). Lehre = SCRUM-533 Phase 3: geänderte fremde Testklassen müssen mit dem Feature zu Prod.
- Quelle der Korrektur: @user im Raum; Diagnose deckt sich mit gemessenem Diff 8e4f1b4..dba7b29 (3 M-Testklassen fehlten im Manifest).

## Deploy-Reihenfolge (Hausmuster)
1. Validate `--manifest manifest/scr536-full.xml -o Prod-Org -l RunRelevantTests` (neue 536-Testklassen fahren check-only mit = Prod-Nachweis)
2. Deploy `--test-level NoTestRun` (Tests laufen NIE echt in Prod — User-Inserts mit 0 delete würden persistent)
3. PS-Read-back: `SELECT PermissionSet.Name, Assignee.Username FROM PermissionSetAssignment WHERE PermissionSet.Name LIKE 'SCRUM487%'`
4. PO-Org-Steps: S1 Queue-Mitglieder (SalesOps_Fallback), S2 Scheduler LeadRedistributionScheduler (System.schedule, Slot-Kollisionscheck), S3 Report-Ordnerfreigabe Sales Management (UI).

## Job-IDs / Ergebnisse (FINAL 2026-12-17)
- Validate #1 (Manifest ohne die 3 Testklassen): 13 ConvertLead-Failures (SCRUM476/386/453) → Manifest-Fix Commit `a6fcf47`. Obsolet.
- Validate #2, Job `0Afg500000HsKpZCAV` (22 Member, RunRelevantTests): einziger Failure = `SCRUM441RueckrufwunschInsert2000Test.ac3_saveResult2000_oneTaskPerRecord_measuredChunking` = known-red-Zeile in `ci/prod-known-test-failures.txt` (SCRUM-500, extern; Drift-Gate whitelistet sie als Warning; CI-Drift-Gate auf ccda8a6 war damit grün). ConvertLead-Failures weg.
- **Deploy, Job `0Afg500000HsLdZCAV`: Succeeded, 22/22 Komponenten, `--test-level NoTestRun`.**
- Read-backs Prod (alle gemessen):
  • `SalesRegionAssignment__c.Countries__c`: FieldDefinition = 1 Zeile ✓
  • ApexClass 11/11 vorhanden: LeadRedistributionBatch/Scheduler, SCRUM536×4, SCRUM386/453/476 (adaptiert), SCRUM487OwnerDistributionTest/FlsTest ✓
  • Queue: Group `00Gg500000AVMJREA5` Name SalesOps_Fallback Type Queue ✓
  • PSA SCRUM487%: 8 Zeilen unverändert (Config_Read/Set/Trace_System je @user + devops-agent@cline.de, Lead_Trace_Read ×2) ✓
  • Report `Sales/SCRUM536_Lead_Fairness`: Retrieve aus Prod = org-Normalisierung seulement (Additionen columnToColumn/isUnlocked/language/dateGranularity/params co=1; null semantische Deletions; Filter/Groupings/scope/timeFrame erhalten) ✓
- **S2 erledigt:** `System.schedule('SCRUM-536 Lead Redistribution', '0 35 * * * ?', new LeadRedistributionScheduler())` → CronTrigger `08eg500000ReowIAAR`, State WAITING, erster Lauf zur nächsten vollen :35. Slot-Kollisionscheck vorher: keine Existing-Schedule auf `0 35 * * * ?` (17 CronTrigger gelesen). Design-L296 behauptete „kein CronTrigger-Readback möglich" — WIDERLEGT, Readback hat funktioniert.
- **S1 offen (Human-UI):** Queue ist deployed, aber Mitglieder pflegt Sales Ops laut Queue-Description über die Queue-UI (Group-Membership nicht deployabel/API-zugänglich).
- **S3 offen (Human-UI):** Report-Folder-Freigabe für Sales Management — nur via UI.

## Release-Tag
- Muster: `release/2026-12-17-SCRUM-536`, EINMALIGER Push (Tag kann nicht umbenannt werden), zeigt auf den Release-Metadaten-Commit auf master (hier: der Manifest-Fix-Commit bzw. der letzte Release-Metadaten-Commit vor Deploy-Ende).
