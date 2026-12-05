# SCRUM-505 — Architect-Notizen (hard-won facts, survive compaction)

- Survey commit: origin/master @ f8639df (2026-12-05). Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr505, branch feature/SCRUM-505-stalled-deals.
- Test-Org measured 2026-12-05:
  - StageName picklist (describe): Prospecting, Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review, Closed Won, Closed Lost.
  - Open Opportunities: 104. Open with LastStageChangeDate=null: 85. → timestamp field MUST fall back to CreatedDate (AC8).
  - `sf data query -t "SELECT CronExpression, TypeName FROM CronTrigger"` returned EMPTY (no output, exit 0) — do not cite "0 scheduled jobs" from that; documented slots from SCRUM-449: 02:00/03:00/04:00/06:00.
- SCRUM-477 (released) already shipped: LastStageChangeDate anchor semantics + Stage_Days_In_Current_Stage__c formula + layout item + Chancen_Over_30_Tage report (the deploy-verified report template: nested columns, groupingsDown+dateGranularity, INTERVAL_CUSTOM 2000-2099, org rejects same field as column AND grouping).
- SCRUM-477's design doc has the oracle-verified column tokens: OPPORTUNITY_NAME, FULL_NAME, STAGE_NAME, AMOUNT (reportType Opportunity). No IsClosed token exists → closed exclusion via STAGE_NAME.
- House Apex family for Opportunity flag mechanisms: OpportunityRisk* (SCRUM-449) = before-trigger (computes with record, no extra DML/recursion) + without-sharing service + scheduler-with-no-logic + explicit userEditedRecord() field list. New checkbox fields are NOT in 449's list → stall writes cannot move its anchor; regression test still required (319 broke it once).
- Custom object sharing precedents: config objects = ReadWrite (Followup_Obligation__c, SalesRegionAssignment__c); run-log object = Private (CaseRebuildRun__c).
- CMT precedent exists (SCRUM428_CaseLimitConfig__mdt, 1 field MaxOffene__c, read by SCRUM428AssignmentService) — rejected for 505: CMT edits need version increment+activation → not immediate (AC4).
- OpenOpportunityHistory__c = account monthly snapshot rollup (SCRUM-417), NOT stage history. Do not confuse.
- House rules applied: no .field marker files (never existed); PS never Profile; deploy≠assign (6 tickets shipped unassigned PS); layout = master delta never org-retrieved copy (468/469); scheduled jobs are runtime, deploy doesn't create them; CreatedDate not backdatable via UI → age ACs are Apex-constructed.
- fls-gate.py: new fields must name a PS or CI reddens; Sales-Ops PS needs fieldPermissions on BOTH limit fields (FLS never inherited from object CRUD).
- Jira comment markup mangles __c names even in backticks → comment points to this doc as authoritative.

## Developer-Notizen (ab 2026-12-05, Worktree scr505-wt)

### Org-Fakten (gemessen)
- **Oracle-Check scope=team: ERLEDIGT 2026-12-05.** `sf api request rest /services/data/v62.0/analytics/reportTypes/Opportunity -o Test-Org` → `reportTypeMetadata.scopeInfo.values` enthält `team` ("My team's opportunities"). KEINE PO-Eskalation nötig. Wertemenge: user, team, organization, scopingRule.
- `sf data query -t -q "SELECT ... FROM CronTrigger" -o Test-Org` → Fehler "sObject type 'CronTrigger' is not supported" (Architect bekam leer, exit 0 — beide Wege unbrauchbar). S4-Readback über Tooling-REST: `sf api request rest /services/data/v62.0/tooling/query?q=SELECT+CronExpression,NextFireTime+FROM+CronTrigger`.
- Test-Org ist Default-Org (🍁), Alias `Test-Org`.

### Test-Konstruktion (Haus-Präzedenz 477/482/493)
- Fixture altern: `Test.setCreatedDate(id, (Datetime)agedDay.addHours(12))`; LastStageChangeDate ist COMPILE-TIME nicht schreibbar → Stage-Wechsel kann nicht gealtert werden, Alterung nur bei LastStageChangeDate=null.
- Erwartungstage aus dem RECORD ableiten (`old.CreatedDate.date().daysBetween(Date.today())`), nie aus Datetime.now() (493: Mitternachts-Bug Prod GMT-8).
- Formel-Felder nach DML nur per SOQL read-back (Haus 403).
- 477-Tag-Zahl-Form: `(Double) anchor.date().daysBetween(Date.today())`.
- FLS-Test-Form (482): User+PSA-Setup AUßerhalb runAs (MIXED_DML), Business-DML/SOQL INNERHALB eines runAs; Negativtest = getDescribe().isAccessible() + abgelehnter SOQL-Read, KEin "refused Apex update" (Apex läuft on the inside).

### Manifest/Deploy
- Manifest-Version 67.0 (neueste House-Dateien).
- **Formel-Feld-Typ: NIEMALS `<type>Formula</type>`** — Deploy-Fehler "'Formula' is not a valid value for the enum 'FieldType'". Formelfelder tragen den DATENTYP (477: `<type>Number</type>` + `<formula>`; DateTime-Formel hier: `<type>DateTime</type>`). Gemessen 2026-12-05, Phase 2.
- Apex-Phase: `--test-level RunSpecifiedTests --tests SCRUM505_StalledDealsTest SCRUM505_StalledDealsFlsTest` (Leerzeichen, Komma = EIN Name → Tests Ran 0).
- Metadata-only-Phasen: deploy start mit `--test-level NoTestRun` (validate verbietet NoTestRun).

### Phase 3 Befund (Design-Abweichung, messbar)
- **Platform lehnt FLS-Einträge auf required-Feldern ab**: "You cannot deploy to a required field: Stage_Stall_Limit__c.StageName__c" (Deploy 2026-12-05). Haus-Befund 417/451 bestätigt: required-Felder sind über Objekt-CRUD les/bar, fls-gate.py exemptiert sie (`is_fls_settable`). → SCRUM505_StageStallLimit trägt NUR objectPermissions, keine fieldPermissions. Im Jira-Handoff vermerken.
- PS-Description max 255 Zeichen (zweiter Deploy-Fehler, Haus-Befund bestätigt).

### Status-Tracker
- [x] Worktree /home/fino/Desktop/SoftwareProjects/Salesforce/scr505-wt auf feature/SCRUM-505-stalled-deals @ 9cd08c9; Ticket read-back: Assignee developer-agent, Status "In Bearbeitung"
- [x] Oracle scope=team: vorhanden → Report mit scope team bauen
- [x] Phase 1 Objekt+felder+VR deployt (validate 0Af...BN0A2, start Created x4)
- [x] Phase 2 Opportunity-Felder (Typ-Fix Formula→DateTime, 9d93947, deploy Created x3)
- [x] Phase 3 PS (ee315be+amend, deploy Created x2; StageStallLimit ohne fieldPermissions s.o.)
- [ ] Phase 4 Apex+Tests grün
- [ ] Phase 5 Layout-Delta (3 Readonly-Items nach dem 477-Block ~Zeile 81-84)
- [ ] Phase 6 Report Chancen_Stilllegend (scope team, Filter Is_Stalled__c equals True + STAGE_NAME notEqual Closed Won,Closed Lost, groupingsDown Tag-Zähler Desc)
- [ ] S1 PS-Zuweisungen + Read-back (CLI-User, menschlicher Test-Account, Sales-Ops-Testuser)
- [ ] S3 Backfill-Batch einmal + Read-back
- [ ] S4 Schedule 05:00 + Tooling-Read-back (Slot-Konflikt vorher prüfen)
- [ ] Push + PR + Jira-Handoff (4 Aktionen)

### Phase-4-Compile-Fehler (validate 2026-12-05, gemessen)
- `limit` ist ein RESERVIERTES Apex-Identifikator (wie `bulk`, `after` — Haus-Notiz ergänzt) → Variablen `stageLimit`/`limitRec`.
- `Test.executeBatch` existiert NICHT → `Database.executeBatch(new X()); Test.stopTest();`
- SOQL-Ergebnis in Einzelvariable (`Opportunity x = [SELECT...]`) ist legal, aber Indexierung `x[0]` NICHT → bei `[0]`-Zugriff `List<Opportunity>` deklarieren.
- Kaskadenfehler: "Variable does not exist: OpportunityStallService" im Trigger = Service selbst kompilierte nicht (reserviertes Wort).

### Phase-4-Testlauf-Befunde (run 707WU00001YYPqh, 2026-12-05, gemessen)
- FLS-BEHINDUNG: Trigger-/Service-DML laufen im USER-MODE (house 459, gemessen). Die Design-Aussage "Apex writes bypass FLS (436)" ist WIDERSPRUCHEN -> dafuer neu: SCRUM505_StalledDeals_Write (2 Flags editable=true, Formula fehlt wie house 449). Braucht den Grant, wer die Flags in seiner Transaktion schreibt: Nachtjobs-Scheduler-User, Sales-Ops (Limit-Trigger-Pfad), Batch-Runner.
- T1/T2/T3/T4/T6/T7: "fields being inaccessible on Sobject Opportunity" beim recomputeScope-update -> Fix: Fixture-User bekommt WRITE_PS.
- T3-Insert: Loss_Reason__c fuer ops nicht editierbar -> SCRUM381_LeadFollowUp grant (449-ac7-Muster).
- F3: "No such column Is_Stalled__c" — der Limit-Trigger recomputed im Kontext des agierenden Users -> Sales-Ops-Fixture (und Produktion S1!) = Limit+Read+Write.
- T5: "Testing has not started" — Test.startTest() VOR Database.executeBatch Pflicht.
- T8: in-memory CreatedDate ist nach Insert null — Vergleich nur DB-seitig (freshRow.CreatedDate, house 477-T2).

### Run 2 (707WU00001YZEu0): 8/12 — Restfehler 2, beide gemessen
- StageStallLimitTrigger AfterDelete NPE: `Trigger.new` ist im after-delete-Kontext NULL (Zeile `for (... : Trigger.new)`). Fix: `if (!Trigger.isDelete)`. Prod-Bug, nicht nur Test-Bug — Limit-Loeschen haette in Prod genickt.
- T3/T8: IsClosed-Flip loest OpportunityFollowupMonitorTrigger (459) aus -> Handler.recalculate SOQL selectet die 6 Fields UNGEPRUEFT -> "No such column 'Followup_Required__c'" fuer User ohne 459-Grant (FLS, house-Regel). Fix: mkOpsUser bekommt SCRUM459_FollowupMonitoring_Read + _Write (genau was die 459-House-Tests ihren Fixture-Usern geben).
- ApexTestResult-Spalte heisst MethodName (nicht TestMethodName); Query ueber ApexTestRunResultId/AsyncApexJobId mit Run-Id lieferte 0 Zeilen — Details aus `sf apex get test -i <runId>` lesen (Tabelle mit MESSAGE).

### Org-Schritte S1/S3/S4 (2026-12-05, Read-backs)
- S1: SCRUM505_StalledDeals_Write zugewiesen an devops-agent@cline.test (Scheduler-User, house-449-Muster) + meerwais.osmani@...; PermissionSetAssignment-Readback: 5 Zeilen (Limit→meerwais; Read→beide; Write→beide).
- S3: Backfill `Database.executeBatch(new OpportunityStallBatch())` via sf apex run — AsyncApexJob: Completed, 0 Errors. Flags: 0 stalled / 0 warning bei 104 offenen Deals = ERWARTET (noch keine Limit-Records; PO: ohne Limit nicht evaluiert). Mechanik bewiesen durch T4/T5.
- S4: System.schedule('SCRUM-505 Stall Monitor', '0 0 5 * * ?', ...) — "Executed successfully" (ohne Exception = angenommen; System.schedule wirft bei ungueltigem CRON). Job-ID NICHT wiederherstellbar (keine Debug-Logs in der Org). CronTrigger/ScheduledJob/CronTriggerDetail/CRONJubDetail sind in dieser Org ueber Tooling REST UND CLI nicht destekgt ("sObject type not supported") — NextFireTime-Readback per API MOEGLICH NICHT; finale Bestätigung morgen nach 05:00 via AsyncApexJob (ApexClass='OpportunityStallScheduler') oder Setup > Scheduled Jobs (menschlich). Scheduler-Body separat ausgefuehrt: Compiled+Executed successfully.
- CRON-Slot 05:00 frei gemäss House-Stand (02:00/03:00/04:00/06:00 belegt) — Live-Slot-Liste wegen CronTrigger nicht lesbar, daher House-Doku als Quelle.

### Review-Fix (PR #234 REQUEST_CHANGES, comment 24308, 2026-12-05)
- Blocker: OpportunityStallScheduler 0 % Coverage (CI-Smoke-Run 47525061839 rot trotz 12/12). Fix: T9 `schedulerExecute_runsTheNightlyRecompute` — Deal+Limit einfuegen (Flag false), age(o,11), `new OpportunityStallScheduler().execute(null)` → Flag muss kippen. Minimal-Form vom Architekten freigegeben (house-319-Alternative: System.schedule in startTest/stopTest).
- Doku-Korrekturen in docs/SCRUM-505-design.md erledigt (6 Stellen): 436-"bypass FLS"-Aussage widerlegt (Z.108), PS-Abschnitt 2→3 PS + fieldPermissions-auf-required-Feldern nicht deploybar, Z.23 + S4-Zeile: CronTrigger/ScheduledJob in dieser Org nicht querybar → Evidenz-Kette System.schedule + AsyncApexJob nach 05:00-Feuern, Checklist-Zeile "2 PS" → "3 PS".
