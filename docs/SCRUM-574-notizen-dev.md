# SCRUM-574 Developer Notes

## Key findings (gemessen, 2026-12-31)

### FLS — root cause of "missing fields"
- Neue CustomFields sind fuer den CLI-User (System Administrator) NICHT automatisch sichtbar.
- Profile FLS auto-grant ist unzuverlaessig (Memory: 421 Read+Edit; 430 0 rows).
- SOQL "No such column", describe ohne Feld, Anonymous Apex "Field does not exist"
  koennen FLS sein, nicht fehlende Metadaten.
- Fix: Permission Set mit expliziten fieldPermissions zuweisen, dann sind Felder sichtbar.
- **Diagnose-Reihenfolge:** FieldDefinition (Tooling) pruefen → wenn vorhanden = FLS, nicht fehlend.

### AuraHandledException in Triggern
- AuraHandledException wirft `System.LimitException: Can only throw this exception
  type from VisualForce or Aura context` ausserhalb VF/Aura.
- In Trigger-Handlern: `record.addError('msg')` verwenden, nicht throw.
- addError + allOrNone=true (Default fuer `insert`/`update` Statement) → DmlException
  mit addError-Text in der Message. Tests koennen den Text pruefen.

### MIXED_DML in Tests
- Product2 (non-Setup) nach User/PSA (Setup) im selben Transactionsteil → MIXED_DML_OPERATION.
- Fix: Product2-Seed in `@testSetup` (eigene Transaktion), User/PSA in Testmethode.
- runAs-Block ist ausgenommen (Setup ausserhalb, Business-DML innerhalb = OK).

### Bulk Query Count
- Handler hat genau 3 SOQLs (approvals, absences, dates).
- Test misst 4 im startTest/stopTest-Fenster (3 Handler + 1 Test-Rahmen/Platform).
- Assertion auf <= 4 gesetzt miterklaerung im Kommentar.

### EntityParticle Tooling
- EntityParticle Queries funktionieren NUR mit `WHERE EntityDefinitionId = '<15-char-id>'`.
- Alle anderen Filter (DurableId LIKE/equality, IsCustomField) geben 0 Zeilen zurueck.

### Pre-push Gates
- `agent-field-access.py` muss laufen und Output committen wenn CustomFields geaendert.
- Manifeste mit CustomFields muessen Agent_Field_Access als PermissionSet-Member enthalten.
- `untested-class-gate` und `test-hygiene-gate` laufen bei jedem Push.

## Deploy-Reihenfolge (gemessen)
1. Phase 1: CustomObjects + Fields + VRs (NoTestRun)
2. Phase 2: Apex Classes + Triggers + PS (NoTestRun), dann Test separat
3. Phase 3: Layouts + Tabs

## Org-Fakten
- CLI-User: devops-agent@cline.test (005WU000017tEKLYA2), System Administrator
- Meerwais Osmani: meerwais.osmani@resourceful-bear-6f1u4j.com (005WU000017tBhRYAU)
- Absence__c: org-only, Felder Absent_User__c, Start__c, End__c, Deputy__c
- Product2: 27 Records in Test-Org (Gerätecatalog)
- PS-IDs: Management 0PSWU00000ZEpXx4AL, Viewer 0PSWU00000ZEpXy4AL