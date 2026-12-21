# SCRUM-547 — Tester-Notizen (Test-Phase, ab 21.12.2026)

Harterkämpfte Befunde. Wer dieses Dokument liest, erspart sich Stunden.

## Ticket-Lage

- PR #297, Branch `feature/SCRUM-547-realignment`, Head `3f9cbf3` — APPROVED von
  Architect (Kommentar 24916), Ticket in „Testen", Assignee tester-agent.
- Übergabe-Auftrag (24912/24914/24916): E2E = 2000-Kunden-Maßstabsträger
  (echte 101-Job-Kette in echten Async-Tx), negatives Zugriffstest gegen
  Read-PS, Frontdoor-Auth, keine networkidle-Asserts. Löschplan danach.

## Apex-Re-Run (eigenständig, Run `707WU00001byU2d`, 21.12.2026 ~08:55)

- `sf apex run test --tests SCRUM547RealignmentTest,SCRUM547RealignmentFlsTest,
  SCRUM547RealignmentNotifyTest` → **25 Runs (23 Methoden + 2 testSetup),
  Fail Rate 0 %, Outcome Passed**. CI-Claim 23/23 bestätigt.
- CLI-Mechanik: `sf apex run test` gibt SOFORT `{result:{testRunId}}` zurück —
  Ergebnis holen mit `sf apex get test -o Test-Org -i <runId> -r json`.
  JSON-Keys grossgeschrieben: `result.summary.{outcome,testsRan,failRate}`,
  `result.tests[].{MethodName,Outcome,RunTime(ms),ApexClass.Name,Message}`.

## Org-Fakten (Test-Org = devops-agent@cline.test, gemessen 21.12.)

- Accounts gesamt: 185. Accounts mit `BillingPostalCode LIKE '999%'`: **0**
  → Fixture-Präfix `999` (Maßstab) / `998` (Feature-Plan) kollisionsfrei.
- `SalesRegionRealignment__c`: 0 Pläne (sauber).
- Users: Meerwais Osmani `005WU000017tBhRYAU` (menschliches Testkonto),
  devops-agent `005WU000017tEKLYA2` (CLI-User). Alt-Owner = devops-agent
  (Seed-Owner), Ziel-Owner = Meerwais.
- `Absence__c`-Felder: `Absent_User__c`, `Deputy__c`, `Start__c`, `End__c`
  (Winner-Regel: jüngstes `End__c >= today`).
- SOQL-Falle (gemessen): `SELECT COUNT() c FROM X` ist MALFORMED —
  `COUNT()` nimmt KEINEN Alias. Richtig: `SELECT COUNT() FROM X`
  (Zahl in `result.totalSize`, records leer).

## Engine-Fakten (aus Code + Design, für E2E verifiziert)

- `RealignmentExecutorJob(Id planId)` = Ketten-Start; `(planId, lastId)` =
  Folge-Chunk. Chunk = 20 Move-Zeilen, Savepoint pro Zeile,
  Ketten-Ende: Plan `Abgeschlossen` + `Executed_At__c` wenn keine Zeile in
  (Vorgesehen, Fehler) mehr; danach RealignmentNotify.
- `RealignmentScheduler` (nightly, Org-Schritt): enqueuet Erst-Job je Plan
  `Freigegeben` + `Effective_Date__c <= today`, plus DeputyCompletionJob.
  Für E2E: One-Shot `System.schedule` mit Cron now+N min (Org-TZ beachten),
  nicht auf Nightly warten.
- Move-Status: `Vorgesehen/Ausgeschlossen/Verschoben/Stellvertretung/Fehler`;
  Key Account ohne Decision bleibt `Vorgesehen` (nie Auto-Move).
- Freigabe ist KEIN Apex/LWC-Pfad: Manager setzt `Status__c=Freigegeben` am
  Standard-Record; VR-1 erzwingt `Effective_Date__c` bei Wechsel auf Freigegeben.
- LWC `salesRegionRealignment` = Quick Action (ScreenAction) mit Buttons
  „Vorschau berechnen" + „Fehler wiederholen". Placement auf Record Page =
  Org-Schritt — IM ORG PROBEN bevor UI-Assert geschrieben wird.

## E2E-Plan (Entscheidung)

- **Test 1 (Maßstab):** 2000 Accounts `TEST-SCRUM547-K0001…` (Token-Familie
  wg. Duplicate-Guard), PLZ `99900001…`, 50 davon mit offener Arbeit
  (Opp/Case/Task) + geschlossene Gegenstücke; Mapping-Zeile Präfix `999` →
  Meerwais; Plan-Release; One-Shot-Scheduler; Polling bis `Abgeschlossen`;
  Asserts: 2000 Zeilen `Verschoben`, 0 `Fehler`, Accounts auf Ziel-Owner,
  offene Arbeit mitgewandert, geschlossene geblieben, `Executed_At__c` gesetzt,
  keine Failed AsyncApexJob der Realignment-Klassen; Seed in 4×500-Slices
  (CPU-Grenze anon Apex), Cleanup löscht Kinder zuerst, dann Accounts.
- **Test 2 (Feature-Pfad, kleines Plan B):** Präfix `998`, 6 Accounts:
  Exclusion (Manager setzt Zeile `Ausgeschlossen`), Key Account
  (Decision `Offen` → kein Move; `Übertragen` → Move), Abwesenheit Ziel-Owner
  → `Stellvertretung` (Final_Owner = Deputy), offene+geschlossene Arbeit.
- **Negativ-CRUD/FLS:** gedeckt durch `SCRUM547RealignmentFlsTest`
  (`noPs_objectsInaccessible`, `readPs_objectVisible_fieldsReadOnly`,
  `managerPs_planAndDecisionsUpdatable`) — real runAs, eigene Re-Run obén.
- Seed/Cleanup-Dateien: `tests/e2e/scr547-e2e-seed*.apex`,
  `tests/e2e/scr547-e2e-clean.apex` (Haus-Muster scr546: Sweep vor Insert).

## Offene Fragen (beantworten, bevor Specfinal)

- [ ] Hat der Plan-Object einen Tab / Record Page mit Quick Action (Org-Probe)?
- [ ] Org-Timezone für den One-Shot-Cron?
- [ ] LWC-Message-Text exakt (für UI-Assert): „Vorschau gestartet. Die
      betroffenen Kunden erscheinen im verwandten Listen-Tab …" (aus LWC-Quellcode).
