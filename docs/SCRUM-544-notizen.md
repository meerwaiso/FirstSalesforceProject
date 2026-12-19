# SCRUM-544 — Notizen (Architekt-Entwurf, 2026-12-19)

Hart erkämpfte Befunde + Verifikationsbefehle, damit Developer/Tester/DevOps die Messungen
nicht wieder von neuem fahren müssen. Alle Werte **read-only gegen Test-Org** gemessen.
Autoritative Spec: `docs/SCRUM-544-design.md`.

## Gemessene Org-Fakten (Test-Org, 2026-12-19)

- **PII-Felder Contact** (für Anonymisierung; exakte Liste „und Ähnliches" = DPO, O-1):
  `FirstName, LastName, Email, Phone, MobilePhone, HomePhone, OtherPhone, AssistantPhone, Fax,`
  `Mailing{Street,City,State,PostalCode,Country}, Other{Street,City,State,PostalCode,Country}, Birthdate`.
  Verify: `sf sobject describe -s Contact -o Test-Org --json`.
- **Keine** bestehenden Löschr-/DSGVO-Felder am Contact (repo grep + describe org = leer).
- **Marketing-Ausschluss:** `MarketingConsentStatus__c` (Picklist) vorhanden; Werte
  `Keine_Einwilligung, Einwilligung_erteilt, Einwilligung_widerrufen, Einwilligung_abgelaufen`.
  FLS gehört SCRUM-531: `SCRUM531_MarketingConsent_Read/_System/_Write` (in Org, **nicht** im
  Repo-Checkout — Checkout stale). Verify:
  `sf data query -o Test-Org -q "SELECT Parent.Label,PermissionsRead,PermissionsEdit FROM FieldPermissions WHERE SobjectType='Contact' AND Field='Contact.MarketingConsentStatus__c'"`.
- **„offen":** Case + Opportunity haben jeweils Standard-`IsClosed` (boolean).
  Case.Status = New/Working/Escalated/Closed. Opp.StageName incl. Closed Won/Lost.
  → offen = `IsClosed=false`.
- **Feldhistorie:** `SELECT COUNT() FROM FieldHistoryArchive` → „sObject type not supported"
  = Indiz, Field-History-Tracking ist **aus** (kein Beweis → Vorbedingung P-1 verifizieren).
- **Cron-Slots belegt** (CronTrigger): 2,3(×4),4,5,6 Uhr + 10:25 + hourly. Vorschlag **1 Uhr**.
  Verify: `sf data query -o Test-Org -q "SELECT CronExpression,StartTime,State FROM CronTrigger"`.
- **Report-Typ `ContactList`** existiert; Org-Scope-Wert = `organization` (Skill-Befund
  2026-12-15). Spalten via `sf api request rest /services/data/v62.0/analytics/reportTypes/ContactList`.

## Haus-Pattern (1:1-Vorbild)

- Batch/Scheduler: `AccountReactivationBatch.cls` + `AccountReactivationScheduler.cls`
  (SCRUM-388). `without sharing`, QueryLocator, 200er-Chunks, Idempotenz, `_Write`-PS.
  Scheduler = **Org-Schritt** (`System.schedule`), nicht Metadata.
- PS: `SCRUM388_AccountReactivation.permissionset-meta.xml` (read) + `..._Write` (read+edit),
  `hasActivationRequired=false`, fieldPermissions readable/editable.

## Befehle, die NICHT funktionieren (nicht erneut versuchen)

- `TriggerDefinition` via Tooling: „sObject type not supported" → Contact-Trigger nur via Repo/Setup.
- `CronTrigger` mit `ApexClass.Name`: Relationship nicht verstanden → nur `CronExpression,StartTime,State`.
- `FieldHistoryArchive`: „not supported" (siehe oben).

## Review-Checkliste für mich (PR-Review später)

- AK8-Negativ-Sonde vorhanden + falsifizierbar (runAs ohne PS, `isAccessible()==false`)?
- PII-Liste + Placeholder (O-1) von PO/DPO bestätigt?
- Deal-Zuordnung (O-2) von PO bestätigt?
- Tests decken alle 8 AK ab (Batch-Test + E2E für DPO-Listen)?
