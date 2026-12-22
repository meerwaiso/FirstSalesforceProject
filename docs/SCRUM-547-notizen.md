# SCRUM-547 Notizen (Architect-Survey 2026-12-20)

Hart erkämpfte Befunde mit Befehl. Survey-Basis: `origin/master @ 1076ca6`.

## Verifizierte Org-/Repo-Fakten

- PLZ→Region-Mechanismus = `SalesRegionAssignment__c`: `Postal_Areas__c` Text(255)
  „kommagetrennte PLZ-Präfixe 20,21,22, längster Präfix gewinnt" (Feld-Description),
  `Countries__c` (SCRUM-536), `Region_Name__c` Text(40) + VR „a region without a name
  cannot resolve a postal code". Befehl: `git show origin/master:…/Postal_Areas__c.field-meta.xml`.
- Matching-Semantik-Lebend: `LeadOwnerDistributionService.cls` → `resolveRegion`
  (Länder-first, PLZ-Präfix-Fallback, `?!`-Kollisionsmarker), `eligibleReps(regionName)`
  public static (L124). Befehl: `git grep -n eligibleReps`.
- `Absence__c` = Org-Objekt, **nicht** im Repo: `git ls-tree -r origin/master | grep -i
  absence` → nur classes/triggers/tests (8 Dateien, kein `objects/Absence__c/`).
  Felder aus `AbsenceSyncHandler.cls`: `Absent_User__c`, `Start__c`, `End__c`, `Deputy__c`;
  Winner-Regel: jüngstes `End__c >= today`, Gleichstand → höheres Id (String-Vergleich).
- SCRUM-457 (Absence) Prod-released 29.11.2026: `docs/RELEASE-NOTES.md` (grep 457).
  Test-Org hielt 2 `Absence__c`-Zeilen (gemessen 2026-12-16, SCRUM-536-design B2).
- Key-Accounts: `Account.Is_Key_Account__c` Checkbox default false, Description
  „SCRUM-471: Manual mark … No scoring, no revenue rule" → manuelles Flag existiert.
- `CustomerTransferJob` (SCRUM-410): Queueable, EINE Transaktion, 4 Bulk-DML + Audit,
  `without sharing`, nur OwnerId; Audit-Objekt `sharingModel=Private`, AutoNumber
  `TRANSFER-{0000}`. Controller = `@AuraEnabled` preview/launch; LWC
  `betreuungsuebergabe` = `lightning__RecordAction` ScreenAction, apiVersion 67.0.
- `SalesDepartureHandoverService` (SCRUM-483): Ziel-Resolution R-1/R-2/R-3,
  `Error_Detail__c` Text(255) deutscher Satz; „a user is of sales iff Rep__c in
  DiscountApprovalManager__c" — Roster in Test-Org 2 Zeilen mit `Region__c=null`
  (SCRUM-536 B2), Prod 0 Zeilen (RELEASE-NOTES 30.11.2026) → Roster als
  Sales-Mitgliedschafts-Filter für 547 unbrauchbar.
- `AccountLockGuard`: auto-cleared nur `Lock_Reason__c` bei Lock-Entfall; Sperre
  blockiert Neuanlage von Opportunities (`OpportunityLockedAccountGuard`), NICHT
  Owner-Wechsel → gesperrte Accounts sind umziehbar.
- Test-Org-Volumen (gemessen 2026-11-27, SCRUM-483-Header): 8 Users, 268 Accounts,
  89 offene Opps → Bulk-Test braucht Test-Daten-Factory.
- House-WebLink-Form: `Forecast_Line__c/webLinks/Rebuild_Forecast.webLink-meta.xml`
  = `onClickJavaScript` + `sforce.apex.execute` (für 547 verworfen → LWC, ADR-6).
- SCHEDULABLE-House: 10+ `implements Schedulable`-Klassen (z. B.
  `LeadRedistributionScheduler`); `CronTrigger`/`ScheduledJob` im Test-Org nicht
  querybar (Haus-Faktum) → Evidence = System.schedule akzeptiert + AsyncApexJob.
- `SCRUM428_Verfuigung__c` (User): Checkbox „erhält NEUE Fälle / abgemeldet" —
  CASE-Routing-Verfügbarkeit (SCRUM-428), NICHT Abwesenheit mit Zeitraum →
  für 547 ist `Absence__c` die richtige Quelle, Verfügungs-Feld nur Doku-Hinweis.
- Namens-Check: `git ls-tree -r origin/master | grep -ic realignment` → 0
  (keine Kollision für `SalesRegionRealignment__c` / `Realignment_Mapping__c` /
  `Realignment_Move__c`).

## Status

- Design committed auf Branch `feature/SCRUM-547-design` (von origin/master @ 1076ca6).
- PO-Fragen 1+2 (Key-Account-Quelle, Abwesenheit) durch Repo-Evidenz beantwortet —
  User-Bestätigung offen, nicht blockierend.
- Offene PO-Bestätigungen: D-2 (offene Cases ziehen mit; AC-Wortlaut B3),
  D-3 (Population), D-4 (E-Mail-Zustellung), D-5 (Timing Execution), D-6 (kein
  Deputy → Fehler+Retry).

## R1-Entscheidung 2026-12-20: Batchable -> gekettete Queueable (Option B)

- Konflikt (Developer-Messung, Ticket-Kommentar 24907): `OpportunityForecastTrigger`
  (SCRUM-527, Opportunity-Trigger) ruft bei Owner-Wechsel `ForecastRecalcBatch.enqueue`
  -> `Database.executeBatch` auf (ForecastRecalcBatch.cls L41) — aus Batch-Execute-
  Kontext verboten (System.AsyncException, zweimal gemessen). Meine Executor-/
  Completion-Batches bewegen Owner offener Opportunities (offene Deals ziehen mit, D-2/AC).
- Verbotene Kontexte laut Plattform-Exception selbst: batch start, batch execute,
  future — Queueable fehlt in der Enumerierung -> erlaubt. Haus-Beleg fuer
  Schedulable->executeBatch: fuenf released Scheduler (AccountLastContactScheduler
  L25, AccountReactivationScheduler L24, CaseReminderScheduler L27,
  ContactErasureScheduler L25, DiscountApprovalEscalationScheduler L9).
- Ablehnung A (Trigger-Guard): touching a released component (527 auf master,
  Merge #256) + aendert still die Recalc-Semantik fuer released Batch-Owner-Pfade
  (483 `moveOpenOpportunitiesChunk` L100-127 bewegt opp-Owner in Batch-Kontext —
  latent, UNVERIFIZIERT im Org, FLS-Gate moeglicherweise No-op). Guardrail: kein einseitiges
  Ueberschreiben einer fremden, bereits releases Architektur.
- B amendert nur die eigene Engine (noch nicht gemergt); Atomizitaet unveraendert
  (Savepoint pro Zeile in der Chunk-Transaktion); Kettenlaenge 3000/20=150 Jobs
  ohne Plattformgrenze.
- FLS-Gate (OpportunityForecastTrigger L22-31): Enqueue nur wenn der agierende
  User FLS auf Is_Committed__c hat -> Engine-Runner braucht SCRUM527_Forecast_Read,
  damit der Recompute real feuert (Org-Schritt Test-Org + Prod-Release).
- 410-Präzedenz eingegrenzt: CustomerTransferJob (Queueable) bewegt opp-Owner,
  aber sein Testlauf nach 527-Merge beweist den Enqueue-Pfad nicht zwingend
  (FLS-Gate koennte im Test-Kontext frueh returnen) — Premiere-Beweiss ist der
  erste konvertierte Chunk-Lauf gegen das T4c-Fixture (Pflicht im Handoff).
