# SCRUM-562 Notizen (Architect)

- Survey am 24.12.2026 gegen `origin/master` Commit `e227213` (SCRUM-561 head).
- Gruppenbaum = Standard-`Account.ParentId`; GroupRollupJob "walks up to the root" (Haus SCRUM-521, `GroupRollupEnqueuer.cls` Header). Merge-Kompensation dort dokumentiert — Rahmenvertrag-Recalc erbt die Frage NICHT automatisch (eigener Trigger).
- Discount-Freigabe Haus SCRUM-509: `DiscountApprovalService.needsApproval(o)` + `Discount_Request__c`-Lifecycle + Close-Won-Gate via `addError` in `DiscountApprovalHandler` (before insert/update). ValRule `No_Won_Without_Approval` deaktiviert, Hard Cap 25 % als ValRule aktiv. Entscheidungsweg läuft über Controller auf Discount_Request__c (445-Picklist-Weg ersetzt).
- Notifier-Haus SCRUM-553 `DemoReservationNotifier`: FeedItem + inline `Messaging.SingleEmailMessage`, E-Mail-Limit-Check, SYSTEM_MODE, `@TestVisible sentInTest`-Naht.
- Escalation-Haus SCRUM-555 `ReferenzEscalationBatch`: je Batch eine Klasse, Chunk 50 via `Database.executeBatch(batch, 50)` im Scheduler; CRON = LAUFZEIT (`System.schedule`), keine Metadata. Manager-Auflösung ADR-3 dort: Mapping (`DiscountApprovalManager__c`: Rep__c→Manager__c) → `User.ManagerId` → Fallback.
- `User.ManagerId` wird bereits in mind. 5 Klassen genutzt (CommissionStatementService, ForecastFreezeBatch, ForecastGuard, ForecastRecalcService, ReferenzEscalationBatch).
- ReportType-Haus SCRUM-561 `SCRUM561_GoodwillUebersicht`: baseObject = Custom-Object, Cross-Object-Spalten als API-Name (`Case__c.CaseNumber`), `<table>`-Element pro Spalte. Report-Ordner: `reports/Sales/...` bzw. `reports/Service/...`.
- Layouts: nur Classic `.layout-meta.xml` im Repo (z. B. `Goodwill_Geste__c-Gutmachungs-Geste Layout.layout-meta.xml`); Lightning-Record-Pages leben in der Org → Org-Step.
- PermissionSet-Naming-Haus: `SCRUMNNN_Feature` (+ `_Write`-Variante, z. B. SCRUM388_AccountReactivation[_Write]).
- Currency/Percent-Shapes: gutwill `Wert_Euro__c` ist der Referenz-Currency-Field im Repo — Developer exakte Shape (precision/scale/digits) aus `objects/Goodwill_Geste__c/fields/Wert_Euro__c.field-meta.xml` übernehmen.
- FLS-Gate: `scripts/fls-gate.py` — JEDES neue nicht-required-Feld braucht fieldPermissions-Eintrag (auch Lookups mit required=false; gemessen SCRUM-550). Required-Felder sind von der Plattform ausgenommen ("You cannot deploy to a required field", gemessen SCRUM-505) und per object-CRUD sichtbar.
- Mixed-DML: Recalc/Batches schreiben nur Business-DML (Vertrag/Stufe/Historie) — keine Setup-DML im selben Transaktion (Haus 550). Deploy/validate erzwingt MIXED_DML NICHT — grün ist kein Beweis.
- Test-Org-User: `devops-agent` (CLI) + Meerwais Osmani (Human). House-Regel: jedes PS wird BEIDEN zugewiesen (Developer in Test-Org, DevOps in Prod) + Read-back.
- OWD: `sharingModel` steht in der object-meta.xml (source-deploybar); exaktes Enum für "Public Read Only" vor Deploy gegen metadataRegistry/Describe verifizieren — nicht raten.
- Renewal-Gate Identität: Mapping/ManagerId-Datenstand in Test-Org VON DEVELOPER MESSEN (SCRUM-467-Lektion: Diskriminator existieren lassen, nicht annehmen). Fallback-Verhalten im Design dokumentiert.

## Developer-Notizen (SCRUM-562 Implementierung)

- Org-Step 5 gemessen 24.12.2026: `Discount_Approval_Config__c` existiert in Test-Org (1 Datensatz) → voller 509-Request-Lifecycle verfuegbar.
- Org-Step 6 gemessen 24.12.2026: `DiscountApprovalManager__c` = 2 Zeilen (Rep__c→Manager__c), 4 User mit `ManagerId != null` → Manager-Aufloesung STRICT testbar; Fallback bleibt fuer unmapped Reps.
- sharingModel-Hausform fuer "Public Read Only" im Repo: `<sharingModel>Read</sharingModel>` (Feiertag__c, Kontingent_Config__c, MarketingConsentLog__c — alle deployed). metadataRegistry der CLI enthalt keine Enum-Werte; Deploy-Validator ist das Oracle.
- `sf data query --json` dieser CLI-Version (2.150.6) liefert leeres `records`-Array fuer COUNT()-Zeilen — `totalSize` bzw. Non-JSON-Summenzeile zaehlen.
- CLI-MD-Form (Haus OpenOpportunityHistory__c/Realignment_Mapping__c): referenceTo/relationshipLabel/relationshipName/relationshipOrder/reparentableMasterDetail/writeRequiresMasterRead.
- Commit d23bdd3: Datenmodell (4 Objekte, 29 Dateien) + Tab.
