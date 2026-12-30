# SCRUM-571 Notizen (Architect)

## Survey-Stand
- Survey gegen `origin/master` = Commit `5980d24` ([SCRUM-570] Trigger-CPU-Optimierung). Worktree `.wt/571`, Branch `feature/SCRUM-571-bestellnummer`.
- Repo-Checkout ist konfiguriert auf `user.name=devops-agent` → commits immer mit `git -c user.name='architect-agent' -c user.email='architect-agent@cline.de'`.

## Org-Fakten (Test-Org, gemessen 2026-12-30)
- Stage-Werte via `sf data query -q "SELECT StageName,IsWon,IsClosed FROM Opportunity GROUP BY StageName,IsWon,IsClosed"`:
  Won-Value ist **`Closed Won`** (nicht `Won`), Lost = `Closed Lost`. 10 Stage-Werte, keine Abweichung.
- `OpportunityStage` ist per `sf data query --use-tooling-api` **nicht** abfragbar ("sObject type 'OpportunityStage' is not supported") → SOQL über Opportunity als Weg.
- Report-Type-Spalten via `sf api request rest /services/data/v62.0/analytics/reportTypes/Opportunity`:
  `OPPORTUNITY_NAME`, `ACCOUNT_NAME`, `FULL_NAME`, `STAGE_NAME`, `AMOUNT`, `EXP_AMOUNT`, `CLOSE_DATE`.
  **Es gibt keine Custom-Feld-Spalte im detailColumnInfo** → Custom-Felder只有在 als Filter/Grouping (`Opportunity.<Field>__c` bzw. `Account.<Field>__c`) nutzbar, nicht als `<columns><field>`.
  `scopeInfo` ist leer `{}` — Scope-Wert nicht aus der API ableitbar; House-Werte aus deployten Reports: `team`, `organization`.

## House-Patterns (alle gegen origin/master gelesen)
- Checkbox-Feld: `objects/Account/fields/Is_Key_Account__c.field-meta.xml` — `defaultValue=false`, kein `<length>`.
- Text-Feld: `objects/Account/fields/Ansprechpartner_Telefon__c.field-meta.xml` — `<length>40</length>`, `required=false`.
- Text-**Formula**-Feld: `objects/Lead/fields/Data_Quality__c.field-meta.xml` — `type=Text` + `<formula>`, **kein `<length>`**, kein precision/scale.
- Cross-Object-Formula auf Opportunity (Account-Feld spiegeln): `objects/Opportunity/fields/Available_Credit_Display__c.field-meta.xml` — `Account.Credit_Limit__c` im Formula, `type=Text`, `trackTrending=false`. **Das ist das bewiesene Muster für AC2.**
- Transition-only Validation Rule: `objects/Opportunity/validationRules/Offer_Won_With_Expired_Offer.validationRule-meta.xml` — `AND(ISCHANGED(StageName), ISPICKVAL(StageName,"Closed Won"), …)`. Genau das AC4-Muster.
- Permission Set: `docs/SCRUM-467-shapes/…/SCRUM467_Offer_Dates.permissionset-meta.xml` — nur `<fieldPermissions>`, keine object-level `userPermissions`.
- Report (Opportunity-Typ, Won/Lost ausgeschlossen, Custom-Field-Filter): `reports/Sales/Chancen_Ohne_Decision_Maker.report-meta.xml`.
- Account-Custom-Field **als Report-Filter** in einem Opportunity-/Account-Report: `reports/Sales/Groesste_Einbrueche.report-meta.xml` (`<column>Account.Open_Value_Drop_Last_Month__c</column>`), `Wartungsvertrag_Renewals_3M` (`Account.Wartungsvertrag_Renewal_Soon__c` = 1).
- FLS-Test-Shape: `classes/SCRUM396BetreuungsstufeFlsTest.cls` — temp User auf `Standard User`, Precondition-Assert auf Object-Access, dann NEGATIVE (`isAccessible()=false`, `isUpdateable()=false`), dann PS zuweisen, dann POSITIVE. `LanguageLocaleKey=en_US` / `LocaleSidKey=en_US` / `TimeZoneSidKey=America/Los_Angeles` (de_DE und UTC werden in dieser Org abgelehnt).
- VR-Test-Shape: `classes/SCRUM467OfferExpiryTest.cls` ac5 — `try { update } catch (DmlException e)` + `msg.contains(...)` + Record-Unchanged-Assert.
- Apex-Class apiVersion in diesem Repo: **63.0** (`SCRUM467OfferExpiryTest.cls-meta.xml`).
- Layouts: `force-app/main/default/layouts/Opportunity-Opportunity Layout.layout-meta.xml` und vier `Account-Account*Layout` existieren im Repo. Opportunity-Layout-Sektionen u.a. `Opportunity Information`, `Other Information`; Account-Layout hat eigene Custom-Sektionen (z.B. `Wartungsvertrag`) mit `<style>OneColumn</style>`.
- **Layout-Falle (Memory 468/469):** nie ein org-retrieved Layout committen — Branch-Datei = master + Delta dieses Tickets. Test-Org-only Felder machen das Prod Drift Gate rot.

## Gate-Fakten
- `scripts/fls-gate.py` `is_fls_settable()`: nur `<required>true</required>` ist exempt. **Alle** neuen Felder (auch Formula/Lookup) brauchen einen `fieldPermissions`-Eintrag (Memory 550).
- Memory: ein VR auf einem STANDARD-Object färbt jede Testklasse rot, die den Rekord speichern kann, wenn sie den VR-Pfad trifft → Design hält den VR bewusst eng (`ISCHANGED(StageName)` + Flag + leer).
