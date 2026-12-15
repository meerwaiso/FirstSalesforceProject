# SCRUM-531 Notizen (Developer)

## Setup
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/FirstSalesforceProject-531, Branch feature/SCRUM-531-marketing-consent (ab master b0932be, Design-Commit 493451b).
- Test-Org Alias = Test-Org (devops-agent@cline.test). Prod-Org existiert — NICHT anfassen.
- Trigger/Class-Meta: apiVersion 68.0, status Active. Object-Meta: deploymentStatus Deployed (Haus).
- Design-Spec: docs/SCRUM-531-design.md (autoritativ). PO-Entscheid M1/M2: Ticket-Kommentar 24631.

## Verifizierte Shapes (Befunde, nicht aus dem Kopf)
- Date-Formula-Feld (proven, git d5f0714 Opportunity.Offer_Expires_On__c):
  `<type>Date</type>` + `<formula>` + `<formulaTreatBlanksAs>BlankAsZero</formulaTreatBlanksAs>` + `<unique>false</unique>`.
  Es gibt KEIN `<type>Formula</type>` — der type = Rueckgabetyp.
- Formula-Funktion fuer "Datum + 24 Monate": `ADDMONTHS(date, n)` (offiziell, help.salesforce.com
  customize_functions). Die Design-Schreibweise `Field.addMonths(24)` (Apex-Dot-Syntax) gilt NICHT in Formeln.
  Blank-Guard: `IF(ISBLANK(Datum__c), null, ADDMONTHS(Datum__c, 24))` (null-Rueckgabe in Date-Formula proven via 467).
- sharingModel Enum fuer Public Read Only: `PublicReadOnly` (git history: 2 Hits; Private/ReadWrite/ControlledByParent im Repo).
- required=true-Field => FLS-exempt: scripts/fls-gate.py:152 skippt required-Felder ("FLS nicht steuerbar")
  => MarketingConsentLog__c.Contact__c bekommt KEINE fieldPermissions-Eintraege (Design-Behauptung bestaetigt).
- Formula-Feld im PS = normale fieldPermissions (Muster SCRUM394 Lead.Data_Quality__c: readable true / editable false).
- Text-Field-Shape: fullName/label/description/type Text/length/required (Error_Detail__c).
- Lookup-Shape: referenceTo/relationshipLabel/relationshipName/required/type Lookup (From_User__c).
- Date-Field-Shape: ConsentDate__c (type Date/required/trackHistory/trackTrending).
- FLS-Test-Muster: SCRUM359NewsletterConsentFlsTest — Standard User Profile, runAs, Describe-Flags;
  de_DE faellt im Test-Org, UTC-rejected => en_US / America/Los_Angeles.

## Report-Hausregel (WICHTIG — Abweichung vom Design, dokumentiert)
- "keine relativen Datumsfilter - 467-Hausregel" (SCRUM520-Report-Kommentar, wörtlich).
- Hausmuster fuer "laeuft in N Tagen ab"-Listen: Boolean-Gate-Formula-Feld + Filter `equals True`
  (Offer_Expiring_14D__c / Renewal_Due_90D__c, beide deploy-geprueft).
  => Zusaetzliches Feld `MarketingConsent_Expiring_30D__c` (Checkbox):
  AND(NOT(ISBLANK(ExpiresOn)), ExpiresOn >= TODAY(), ExpiresOn - TODAY() <= 30).
  Design-ADR-3 (ExpiresOn-Formula) bleibt; das Gate ersetzt nur den unzuverlaessigen relativen Filter.
- Grouping CONTACT_OWNER (Architect via Analytics API verifiziert = Contact.Owner.Name; NICHT OWNER_FULL_NAME).
- Grouping-Feld NICHT in <columns> wiederholen (Deploy rejectet — 467/520-Befund).
- timeFrameFilter: CREATED_DATE, INTERVAL_CUSTOM 2000-01-01..2099-12-31 (467/520-Muster).
- Column-Keys fuer ContactList (Contact-Name-Spalte etc.) ERST nach Field-Deploy via
  `sf api request rest "/services/data/v62.0/analytics/reportTypes/ContactList"` pruefen.

## Deploy-Plan (gemessene Lehren)
1. Core-Deploy (Object, 5 Contact-Fields, 2 VRs, Trigger, 4 Klassen): `sf project deploy validate` dann
   `sf project deploy start --test-level NoTestRun` (Stale-PS-Lehre: Tests, die neue PS mitspielen lassen,
   rotieren beim Deploy mit Tests).
2. UI-Deploy (3 PS, Layout, Report): validate + start, ebenfalls NoTestRun.
3. Tests DANACH separat: `sf apex run test` (eigene Klassen).
4. PS-Zuweisung: `sf org assign permset -n <PS> -o Test-Org -b devops-agent@cline.test` (+ Test-Accounts);
   Readback PermissionSetAssignment + Feld-Readback.
5. Batch schedulen: System.schedule('0 0 2 * * ?', new MarketingConsentExpiryBatch()) via anon Apex.
6. Backfill: MarketingConsentGoLive.backfillNoConsent() — LAEUFT OHNE die 4 Legacy-Records
   (NewsletterConsent__c=true ausgeschlossen; Veto-Fenster des Users offen, PO-Kommentar 24631).
   migrateLegacy() ist im Code, wird ABER NICHT ausgefuehrt bis Veto-Fenster vorbei.

## Org-Fakten (Architect, 15.12.2026, Test-Org)
- 696 Contacts; NewsletterConsent__c=true auf 4, alle mit ConsentDate__c.
- Alte PS SCRUM359_NewsletterConsent nur an devops-agent zugewiesen.
- Keine Namens-Kollisionen fuer MarketingConsent*.

## Status-Log
- [x] Design + Ticket gelesen, Worktree steht, alle Haus-Shapes verifiziert
- [ ] Core-Files geschrieben
- [ ] Core deployed
- [ ] reportTypes/ContactList Column-Keys geprüft, Report geschrieben
- [ ] UI deployed (PS/Layout/Report)
- [ ] Tests gruen, PS zugewiesen + Readback, Batch geschedult, Backfill gelaufen
- [ ] PR + Handoff
