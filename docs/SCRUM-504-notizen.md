# SCRUM-504 Notizen (Architect) — harterkämpfte Befunde

Alle Befunde am 2026-12-04 gegen Test-Org/Prod-Org verifiziert (Kommando jeweils genannt).
Dieses Dokument übersteht Kontext-Verdichtung — zuerst lesen, dann arbeiten.

## Org-Befunde

- **Inaktiv-Marker = `Account.Is_Inactive__c`** (Checkbox, Label „Inaktiv", SCRUM-388,
  systemgepflegt durch nächtlichen Batch). Nachgewiesen via Tooling-API
  (`FieldDefinition`, Test-Org UND Prod-Org) + Prod-SOQL-Readback `'false'` +
  `scripts/fls-check.sh Account Is_Inactive__c <org>` (beide Orgs).
  Das Ticket verlangt ausdrücklich: Marker-Feld suchen, nie raten — erledigt, hiermit belegt.
- **FLS-Wand (Test-Org):** `Is_Inactive__c` existiert, ist aber nur über
  `SCRUM424_RestoredProfiles` + `AncCrmIntegrationUser` granted — BEIDE in Test-Org
  an niemandem zugewiesen (fls-check.sh 2026-12-04). Folge: anon. Apex-Compile UND
  REST-SOQL schlagen mit „No such column" fehl (beide Wege probiert, reproduziert).
  → SCRUM504-PS grantet `Is_Inactive__c` selbst (self-contained, kein reliance auf 388/424-PS).
- **`Task.Type` ist FLS-invisible für den CLI-User** (beide Orgs): fehlt in
  `sobject describe`, REST-SOQL „No such column". Konsequenz: Controller darf
  Task/Event-Felder NICHT zur Laufzeit queryen (deshalb Rollup statt Live-Query,
  ADR-2). Nachweise für Type-Werte NUR über Apex-Tests (SCRUM-413-Präzedenz:
  CI-grüne Tests inserten `Type='Call'`/`'Email'`, `Status='Completed'` — Werte existieren).
  Developer/Tester: nicht per CLI-SOQL proton.
- **Datenlage Test-Org (2026-12-04):** 325 Accounts, 1 Task
  (WhatId=Opportunity, Status='Not Started', ActivityDate=2027-01-15), **0 Events**.
  → Backfill-Run ändert ~0 Records (erwartet und korrekt, SCRUM-413-Formulierung).
  Alle ACs werden synthetisch per Apex-Test bewiesen; E2E seet eigene Testdaten.
  All-Day-Event-Repräsentation (EndDateTime null vs. gesetzt) in Test-Org NICHT
  beobachtbar (0 Events) — Developer verifiziert beim Implementieren; Regel ist für
  beide Repräsentationen korrekt geschrieben (ADR-4).
- **Namenskollision:** keine `Last_Contact_*`/`Needs_Attention*`-Felder auf Account
  (Tooling-Scan Test-Org). Standardfeld `LastActivityDate` existiert, ist aber etwas
  anderes (letzte Aktivität ANY-Typ, platform-eigen) — wird nicht angefasst, nicht
  verwendet; im Feld-Description auf Verwechslung hinzuweisen.
- **Account-OWD = Public Read/Write** (SCRUM-467 gemessen 2026-11-21, zitiert — nicht
  neu gemessen; OWD ist nicht SOQL-abfragbar). AC5 läuft deshalb über den OwnerId-Filter,
  nicht über Record-Sharing.
- **Scheduler-Zitfen im Test-Org belegt:** 2 Uhr = SCRUM-388
  (`AccountReactivationScheduler`), 6 Uhr = OpportunityOverdueScheduler.
  → SCRUM-504 bekommt **3 Uhr** (`0 0 3 * * ?`). Registrierung ist ein Org-Schritt
  (`System.schedule` = Runtime-Objekt, KEIN Metadata-Deploy; CronTrigger-Readback).
- **FlexiPage/Tabs:** Repo trackt nur Objekt-Tabs, keine FlexiPages, keine LWC-Tabs.
  House-Muster für LWC-Zugang = Org-Schritt (Placement), wie bei customerduplicates/483.
  (Merkzahl: FlexiPage RecordPage activating braucht eine RECORD-ID — E2E öffnet echte
  Account-Datensätze, SCRUM-460-Lektion.)

## Repo-Befunde (origin/master, Commit e3b11d8)

- **Templates (alle verifiziert gelesen):**
  - Datumsfeld: `objects/Contact/fields/Last_Real_Contact_Date__c.field-meta.xml` (413)
  - Picklistfeld: `objects/Account/fields/Company_Size__c.field-meta.xml` (476, `<valueSet><valueSetDefinition>`)
  - Lookup/Text auf Account: `docs/SCRUM-483-shapes/.../Handed_Over_From__c.field-meta.xml`
  - Trigger+Handler+Rebuilder: `LastRealContactDateTrigger.trigger` + `LastRealContactDateRebuilder.cls` (413)
  - Scheduler: `AccountReactivationScheduler.cls` (388, `global … implements Schedulable`, nur Batch-Start)
  - FlsTest: `SCRUM413LastRealContactDateFlsTest.cls` (runAs ohne PS: isAccessible=false; PSA; mit PS: true + isUpdateable=false)
  - LWC apiVersion 67.0: `lwc/customerduplicates`
  - Apex apiVersion 63.0: neueste Klassen (SCRUM497)
- **Kein `__r.Name`-Präzedenz** in lwc/ ODER classes/ (git grep) → „von" als Text-Snapshot,
  kein Lookup(User) (User-FLS zur Laufzeit unbewiesen; ADR-2).
- **LWC-Naming:** `scr428ContactForm` (Präfix-Muster) → `scr504LastContact`, `scr504AttentionList`.
- **Keine Account-Layouts im Repo** (`git ls-tree objects/Account/layouts` leer) → kein
  Classic-Komponenten-Teil; Anzeige = LWC auf Lightning-Recordpage (Org-Schritt).
- Task-Trigger/Handler-Muster 413: `without sharing`, `mustWrite`-Guard (nur bei echter
  Änderung DML), Rebuilder-Batch chunkt, `runOnce()`, finish() No-op — 2. Lauf = 0 Writes.

## Arbeitsstand

- Worktree: `/home/fino/Desktop/SoftwareProjects/Salesforce/scr504-wt`,
  Branch `feature/SCRUM-504-last-contact` von `origin/master` (e3b11d8).
- Design-Doc: `docs/SCRUM-504-design.md` (dieselbe Branch).
- Jira SCRUM-504: Status „Zu erledigen", Assignee architect-agent (gelesen 2026-12-04).
  Übergabe: Developer-Agent, Spalte „Implementierung" (Status „In Bearbeitung").
