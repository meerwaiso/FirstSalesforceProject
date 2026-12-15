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
- sharingModel Enum fuer Public Read Only: `Read` — NICHT `PublicReadOnly` (Dry-Run-Fehler 15.12.;
  belegt via @salesforce/types metadata.d.ts Union + erfolgreichem Deploy 0AfWU00000dy2gP0AQ).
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

## Befund 15.12. ~19:00 — "No such column" war FLS, nicht Fehl-Deploy
- Core-Deploy 0AfWU00000dy2gP0AQ (20 Komp, NoTestRun) SUCCEEDED — die Felder waren da ("Unchanged"
  im Folgedeploy = Beweis).
- Aber SOQL/describe/retrieve/reportType zeigten "No such column"/ leer: die 5 Contact-Felder
  hatten KEINEN FLS-Grant, weil das PS-Tripel in scr531-ui.xml lag (noch nicht deployed).
  Skill salesforce-describe-first §4: "No such column" ist nie Beweis fuer Abwesenheit.
- FIX: manifest/scr531-ps.xml (3 PS) deployed (Created) + zugewiesen via
  `sf org assign permset -n <PS> -o Test-Org -b <user>` (-b = --on-behalf-of, aus --help).
- Readback: devops-agent@cline.test -> Read+Write+System; meerwais.osmani@resourceful-bear-6f1u4j.com
  -> Read+Write. SOQL auf MarketingConsentStatus__c danach: funktioniert.
- Lesson: PS-Tripel ins ERSTE Deploy-Manifest (core) legen — nie in ein spateres UI-Manifest;
  sonst ist jede Feld-Verifikation vor der Zuweisung todesmoeglich.

## Befund 15.12. Test-Laeufe + Go-Live (alle Zahlen selbst gemessen)
- Erstlauf 707WU00001aigAG: 9/13. Fixes in 10ec5ee: (1) Default-Picklist traegt den Alt-Status
  'Keine_Einwilligung' (ein Insert ist nie blank), (2) Insert-mit-Status loggt Old_Status NULL
  (Test hatte '' erwartet), (3) Fixture-Insert MUSS inside runAs stehen — Contact-DML ausserhalb
  nach Setup-DML (User/PSA) loft MIXED_DML_OPERATION, (4) System-PS hat objectPermissions
  create only (Design) -> Log-Feld-Asserts auf isCreateable, nicht isUpdateable.
- Zweillauf 707WU00001aiZjx: 13/13 Pass, 100%.
- Report live: Marketing/Marketing_Konsent_Ablauf_30_Tage, Id 00OWU00000SFnRh2AL (Readback via
  Report-Query). Spalten-Keys im ReportType AREST-API: object-qualifiziert
  ('Contact.MarketingConsentStatus__c'), Kategorie 'Contact: Custom Info'; CONTACT_OWNER =
  Contact.Owner.Name in reportTypeMetadata.categories.
- SOQL-Parser-Befund: blosses COUNT() wird abgelehnt ('unexpected token: COUNT()') bzw. liefert
  leere records — IMMER COUNT(Id)/COUNT(Feld) verwenden.
- Go-Live (anon Apex, scratch/golive531.apex): CronTrigger 08eWU00000wyjiW
  'MarketingConsentExpiryDaily' WAITING, 0 0 2 * * ?; backfillNoConsent() = 692 Contacts auf
  Keine_Einwilligung; die 4 Legacy-Records (NewsletterConsent__c=true) bleiben status-null
  (Veto-Fenster); MarketingConsentLog__c = 0 Zeilen (Exemption wirkt). 692+4=696.
- migrateLegacy() NICHT ausgefuehrt — wartet auf PO/User-Veto-Fenster (Kommentar 24631).

## Befund 15.12. ~18:50 — CI-Smoke-Gate (FLS-Gate) rot; Fix: ExpiryTest auf runAs
- CI 'Metadata, Apex & Session Smoke' auf PR #262 (Run 49605822339) FAILED in 7s — nicht die
  Tests, sondern fls-gate.py: SCRUM531MarketingConsentExpiryTest.cls referenziert neue Felder
  OHNE System.runAs( (Hausregel SCRUM-442: geschaeftliches DML/SOQL in Testklassen, die neue/
  geaenderte Felder anfassen, inside runAs(PS-User); Setup-DML strikt zuerst).
- Die Feld-Checks selbst: alle 9 Felder 'ok' — PS-Eintraege UND die Zuweisungen an devops-agent
  + Meerwais werden vom Gate anerkannt (Readback bestaetigt).
- Fix: ExpiryTest umgebaut — userWithWritePS()-Helper (Standard User + Write PS), Fixture-Insert,
  Batch-Execute und Feld-SOQL inside runAs; Marker-Asserts ausserhalb. Lokal 13/13, 100%
  (Run 707WU00001aikvG). Lesson: runAs( gehoert in JEDE Testklasse, die neue Felder anfasst —
  der Gate-Zwang ist statisch; lokale RunSpecifiedTests-Laeufe zeigen ihn nicht.

## Befund 15.12. ~19:10 — Coverage-Fix (Review-Runde 1, Architect 24634): GoLive-Tests
- CI-Apex-Gate auf 6e1fd21: MarketingConsentGoLive 0% Coverage -> neue Klasse
  SCRUM531MarketingConsentGoLiveTest (2 Methoden), Asserts gem. GitHub-Review.
- Befund A: Picklist-Default => ein Insert traegt NIE blanken Status; blank (null) gibt es
  nur per Update. Dieser Uebergang selbst loggt 1 Manuell-Zeile (Keine->null, nicht exempt)
  -> '0 Log-Zeilen' als Absolutwert waer False; korrekt: Log-Count vor = nach Backfill
  (Scaffolding-Zeilen bleiben). Im Testkommentar dokumentiert.
- Befund B: runAs(Write-PS)-User kann SCRUM-359-Felder (NewsletterConsent__c, ConsentDate__c)
  nicht anfassen ('fields being inaccessible', Zeile 58/96 im Erstversuch) -> Test-User
  bekommt ZWEI PS: SCRUM531_MarketingConsent_Write + SCRUM359_NewsletterConsent (nie eine
  released PS weitern; ehrliches Analogon: devops-agent haelt beide fuer den Live-Backfill).
- Befund C: SCRUM-359-VR verlangt ConsentDate__c bei NewsletterConsent__c=true
  (FIELD_CUSTOM_VALIDATION_EXCEPTION beim Fixture-Insert) -> Fixture bekommt Datum
  (wie alle 4 echten Legacy-Records).
- Lokal 15/15, 100% (Run 707WU00001aiHFS). migrateLegacy() inside @isTest rollt zurueck —
  Veto-Fenster unbeeinflusst (im Testkommentar vermerkt, gem. Review-Hinweis).
- migrateLegacy-Asserts: Status erteilt, Datum uebernommen, Quelle Legacy_Uebernahme,
  1 Manuell-Log-Zeile mit blankem Alt-Status pro migriertem Contact.

## Status-Log
- [x] Design + Ticket gelesen, Worktree steht, alle Haus-Shapes verifiziert
- [x] Core-Files geschrieben (16fbb94) + Dry-Run-Fixes (a4d310a, 1845a9e)
- [x] Core deployed (0AfWU00000dy2gP0AQ, 20 Komp, NoTestRun)
- [x] PS deployed + zugewiesen + Readback (s. Befund oben)
- [x] Report geschrieben + deployed (613021b; Id 00OWU00000SFnRh2AL)
- [x] Tests gruen: 13/13, 100% (Fixes 10ec5ee; Lauf 707WU00001aiZjx)
- [x] Batch geschedult (08eWU00000wyjiW), Backfill gelaufen (692/4/0)
- [ ] PR + Handoff (PR-Link + Ticket-Kommentar folgen in diesem Zug)

## SCRUM-532 — AC7-Reporttyp-Fix (Custom ReportType Marketing_Kontakte)
### Haus-Konventionen (verifiziert am Repo, 15.12.)
- CRT-Datei: reportTypes/<DeveloperName>.reportType-meta.xml; Shape = baseObject /
  category=other / deployed / description / label + sections>columns
  (checkedByDefault, field, table) + masterLabel innerhalb sections; KEIN join
  (Belege: SCRUM483_Meine_Uebergabes, SCRUM521_Schluesselkunden_Gruppen).
- Report referenziert den Typ MIT __c-Suffix: <reportType>Marketing_Kontakte__c</reportType>;
  Manifest-Member OHNE __c (Hausmuster scr396-phase2a-reporttype.xml).
- Spalten-/Filter-/Gruppierungs-Keys in CRT-Reports: Format <BaseObject>$<TypField>
  (Haus-Beleg SCRUM483.report: SalesDepartureHandover__c$Status__c; Relationship-Pfade
  wie $From_User__c.Name) — NICHT die ContactList-Dot-Form (Contact.Field) und auch
  nicht die Standard-Keys (FIRST_NAME/CONTACT_OWNER).
- Deploy-Reihenfolge: Typ zuerst, Report danach (scr396: "Report cannot reference it
  until deployed"). Member scr531-ui.xml + Phase-Manifest scr532-phase-reporttype.xml.
- Contact.Owner.Name-Relationship per SOQL verifiziert (SELECT Owner.Name FROM Contact
  -> liefert Owner-Namen) -> Owner-Spalte im Typ: field Owner.Name, table Contact.
- Der finale Gruppierungs-Key wird per Analytics-Describe (detailColumnInfo) nach dem
  Typ-Deploy bestaetigt, nicht geraten (Architect 24641).
### Status
- [x] Phase 1: CRT deployed (Oracle 0AfWU00000dyKi90AE; Commit 0468e1f)
- [x] Describe: Keys bestaetigt — detailColumnInfo ist das Analytics-Namespace (Dot-Form
      mit __lookup-Suffix); das Report-XML nutzt das $-Namespace (Contact$Owner.Name)
- [x] Phase 2: Report umgestellt + deployed (Commit 77b3f28; Oracles 0AfWU00000dyKv30AE
      + 0AfWU00000dyKyH0AU; dazwischen CREATED_DATE -> Contact$CreatedDate-Fix)
- [x] Verifikation: Fixture 003WU00001xBjfFYAS (KEINE AccountId, Gate true, ExpiresOn
      2027-01-10) im echten Report-Run (GET /analytics/reports/<id> liefert factMap):
      0!T rows=1, Zellen [-, TEST-SCRUM532-VERIF, Einwilligung erteilt, 10.01.2025,
      Web-Formular, 10.01.2027], Owner-Gruppe label "devops-agent". Sweep gelaufen,
      Reststand gemessen: Contact 0, Log-Zeile zur Fixture 0.

### Befund Phase-2-Oracle (15.12.)
- `CREATED_DATE` ist in CRT-Reports UNGUELTIG als timeFrameFilter-dateColumn
  ("Invalid field name: CREATED_DATE", Validate 0AfWU00000dyKqD0AU) — anders als im
  Standardtyp ContactList. Die dateColumn muss eine Spalte des Typs sein (Haus-Prezedenz
  SCRUM483: object-eigenes Datumsfeld). Fix: Spalte `CreatedDate` in den Typ aufnehmen,
  dateColumn = `Contact$CreatedDate`.
- Alle uebrigen $-Keys hat der Oracle akzeptiert (Spalten, Filter, Gruppierung
  `Contact$Owner.Name`) — der eine Fehler war die Formatfrage los, nicht die $-Notation.
