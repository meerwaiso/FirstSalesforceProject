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

## Developer-Notizen (SCRUM-544 Implementierung, ab 2026-12-19)

- **Phase 1 DEPLOYED (Test-Org, 2026-12-19, Job 0AfWU00000e4QRV0A2):** 8 Felder +
  2 VRs created, validate RunRelevantTests = 0 Tests/0 Failures, deploy NoTestRun.
  **Längen-Limits (zweimal gerödert, gemessen):** MasterLabel ≤ **40** Zeichen;
  ValidationRule **errorConditionFormula-Meldung UND description ≤ 255** Zeichen.
  CustomField-Descriptions durften lang sein (nicht gerügt) — VR/Label sind streng.
- **Phase 2 Deploy-Reihenfolge (Memory-Regel):** Tests, die ein NEUES PS per Name
  abfragen, schlägt beim Deploy MIT Tests fehl (stales PS) → Phase 2 per
  NoTestRun deployen, dann `sf apex run test` einzeln.
- **Worktree:** `/home/fino/Desktop/SoftwareProjects/Salesforce/wt-scrum-544`, Branch
  `feature/SCRUM-544-dsgvo-loeschprozess` (Basis `31866b7`). Shared Checkout angefasst: nein.
- **O-3 GELÖST (gemessen 2026-12-19, Tooling):** `EntityDefinition` LIKE `%AccountEngagement%`
  = 0 Zeilen; LIKE `MarketingCloud%`/`%Simplify%` = 0 Zeilen → **keine** Marketing
  Cloud/Account Engagement in Test-Org angeschlossen. Kein Mirroring nötig (Test-Org).
  Prod-Check bleibt Release-Phase (Drift-Gate). Befehl:
  `sf data query -t -o Test-Org -q "SELECT QualifiedApiName FROM EntityDefinition WHERE QualifiedApiName LIKE '%AccountEngagement%'"`.
- **MarketingConsentTrigger-Interaktion (SCRUM-531, Repo):** `guardRegrant` (before update)
  blockiert Rückkehr auf `Einwilligung_erteilt` aus Widerruf/abgelaufen, wenn Date ODER
  Source unverändert (`if (sameDate || sameSource) addError`). → **O-4 Rückzug-Restore auf
  „erteilt" ist nicht trivial** (altes Date/Source wäre „unverändert" → Fehler). Decide:
  AK6 strikt implementieren (Rueckzug_Datum/Benutzer, keine Löschung); Consent-Restore
  erst nach User-Bestätigung O-4, dann mit gespeichertem Vor-Zustand + neuem Date/Source.
- **Audit-Log-Interaktion:** `writeAuditLog` legt bei Consent-Statuswechsel eine
  `MarketingConsentLog__c`-Zeile an — DML im **handelnden Benutzer-Modus** (Haus-Befund
  SCRUM-505). Wer eine Löschanfrage erfasst (Trigger setzt Consent → Widerruf geloggt),
  braucht Create-Zugriff auf `MarketingConsentLog__c` → **Erfasser müssen zusätzlich
  SCRUM531_MarketingConsent_Write/_System haben** → in O-5-Rollout und Handoff flaggen.
- **Report-Spalten-Vokabular (belegt, Repo `Sales/Betreuungslast_nach_Firma`, ContactList):**
  Spalten `FIRST_NAME`, `LAST_NAME`, `Contact.<Feld>__c`, `OWNER_FULL_NAME`;
  `ACCOUNT.NAME` nur als `groupingsDown` (nicht in columns — Deploy verweigert Dublette);
  `params co=1`; `timeFrameFilter LAST_ACTIVITY/INTERVAL_CUSTOM`; `scope organization`.
  reportTypes-API-Body liegt verschachtelt unter `result.body` (String) →
  `reportExtendedMetadata`; `detailColumnInfo` kam LEER → Repo-Belege statt API raten.
- **8. Feld ergänzt (Design delegiert Dedup-Mechanik an Developer):**
  `Loeschanfrage_Benachrichtigung_Zuletzt__c` (DateTime) — Marker für Owner-Benachrichtigung
  (AK4): erstem-blocked-Versand + Wiederholung nach 7 Tagen (O-4-PO-Vorschlag: einmal +
  wöchentlich). Konstante `NOTIFICATION_INTERVAL_DAYS = 7` im Batch.
- **O-2 umgesetzt account-basiert** (PO-Empfehlung, konservativ): Block-Prüfung über
  `Opportunity WHERE AccountId IN (Kontakt-Accounts) AND IsClosed=false`; gekapselt in
  einer Methode, umstellbar falls User enger entscheidet.
- **Feld-XML-Muster (Repo-Belege):** Date-Formula = `Opportunity.Offer_Expires_On__c`
  (`formulaTreatBlanksAs BlankAsZero`, ISBLANK-Guard); Lookup(User) =
  `Case.Wiedervorlage_Von__c`; DateTime = `Account.Handed_Over_On__c`; Date =
  `Contact.Last_Case_Date__c`; Picklist = `Contact.MarketingConsentStatus__c`.
- **Test-Patterns:** `SCRUM388AccountReactivationTest` fährt `execute()` chunksweise DIREKT
  (Org-Wrapper verweigert executeBatch bei QueryLocator > 1 Chunk) + `driveBatchAcrossChunks`;
  FLS-Negativ = Standard-User-Profil + `System.runAs` + `getDescribe().isAccessible()`
  (`SCRUM531MarketingConsentFlsTest`); runAs umgeht FLS NICHT; de_DE/Locale: en_US +
  America/Los_Angeles (verifiziert in SCRUM-359).
- **Layout:** `Contact-Contact Layout` liegt im Repo; KEINE Contact-Flexipage → Layout
  steuert die UI. Geplanter eigener Section „DSGVO-Löschprozess" nach den bestehenden
  Sections; Felder mit Behavior Edit (anfragebezogen) / Readonly (Automation+Formel).
- **Phase 2 DEPLOYED (Test-Org, 2026-12-19, NoTestRun):** 3 Klassen + Trigger + 2 PS
  created. Validate vor Deploy: **12/12 Tests grün** (RunSpecifiedTests
  ContactErasureBatchTest, Job 0AfWU00000e4Qw90AE). Fixes, die den Weg dorthin waren:
  - **Apex-Parser ablehnt `COUNT()` mit Alias** in Aggregate-SOQLs — Haus-Muster ist
    `COUNT(Id) cnt` (belegt: AccountDataQualityService, CampaignRollupService).
    Bare `COUNT()` in Einzel-Queries (Test-Asserts) kompiliert.
  - **`list` als Variablenname wirft Parse-Kaskaden** („Unexpected token 'list'") —
    umbenannt in `ownerContacts`. (Ursache unclear, aber Reproduktion eindeutig.)
  - **AFTER-Trigger: `Trigger.new` ist READ-ONLY** — Feld-Zuweisung wirft
    `System.FinalException: Record is read-only`. Fix: teils `update` auf frisches
    `new Contact(Id=…)` (Handler umgebaut, Commit dec0a6b).
  - **Org lehnt `setWhatId(ContactId)` bei SingleEmailMessage ab:** INVALID_ID_FIELD
    „SaveAsActivity is not allowed with whatId that is not supported as a task whatId"
    → setWhatId entfernt, Kontaktbezug nur im Text.
  - **Case-VRs (Org):** geschlossener Case braucht `Ursache__c` (z.B. 'HowToAnfrage')
    UND `Customer_Satisfaction__c` (Picklist 'Score_1'…'Score_5') — Haus-Werte aus
    SCRUM365OpenCountVerifyTest.
  - **`end` ist reserviert** (Memory) + Apex-Listen haben **kein `sublist`** —
    expliziter Index-Loop wie Haus-388.
  - **Defensive Eligibility-Prüfung im Batch-execute()** (Status='Offen', Fälligkeit
    <= asOf): Test lieferte fremden Scope → zurückgezogene Anfrage wurde anonymisiert.
  - **Bulk-Test-Assert über Ids, nicht LastName:** anonymisierte Kontakte tragen
    LastName='GELÖSCHT' und fallen aus 'Bulk544_%'-Filtern heraus.
  - **Dedup-Test deterministisch:** Vergleich gegen ALTEN Stempel (afterFirst-8d),
    nicht gegen einen zweiten DateTime.now() (Millisekunden-Kollisions-Fall).
- **Commits:** 3498104 (Phase 1), b198d54 (Phase 2 Roh), dec0a6b (Compile-/Test-Fixes),
  99a990b (Phase 3 Reports+Layout), Notes-Final (diese Datei).
- **Phase 3 DEPLOYED (Test-Org, 2026-12-19, NoTestRun):** 2 Reports (`Sales/SCRUM544_Offene_Loeschanfragen`,
  `Sales/SCRUM544_Loeschungen_12Monate`) Created, `Contact-Contact Layout` Changed (Section
  „DSGVO-Löschprozess", 8 Felder). Validate davor: `0AfWU00000e4RNZ0A2` grün.
  - **Neue Längen-Grenze: Report-Description ≤ 255** (gleiche Regel wie VR-Description/Message).
  - **Report-Retrieve funktioniert NICHT** (`sf project retrieve start --metadata "Report/…"` →
    RegistryError; package.xml-Variante → „Nothing retrieved") — Repo enthielt die SCRUM-Reports
    bereits (467/483/520/536) → Haus-Belege für Spalten/Filter/timeFrameFilter dort abgeleitet.
  - **Layout-Readback:** `sf project retrieve start --metadata "Layout:…"` → „Nothing retrieved"
    (Registry-Problem wie bei Reports). Der Deploy-Result „Contact-Contact Layout changed" ist
    der Server-Readback.
  - **Kosmetik (bewusst nicht redeployt):** Description von Report 1 hat einen fehlenden Platz
    („…zuerst),gruppiert…") — Repo und Org sind identisch, kein Drift.
- **PS-Zuweisung + Live-Check (Org-Schritt S3, nur Verifikation; Rollen-Rollout bleibt O-5):**
  `SCRUM544_Loeschanfrage` + `_Write` zugewiesen an CLI-User `devops-agent@cline.test`
  (005WU000017tEKLYA2) und menschlichen Test-Account `mehrwais.osmani@resourceful-bear-6f1u4j.com`
  (005WU000017tBhRYAU); `SCRUM531_MarketingConsent_Write` war beiden schon zugewiesen (531-Arbeit).
  Readback: 4 PSA-Reihen + `scripts/fls-check.sh Contact Loeschanfrage_Datum__c` → „Sichtbar für
  devops-agent@cline.test".
  **Live-Check (echte Org-Session, nicht Test):** Kontakt mit `Loeschanfrage_Datum__c=2026-12-19`
  angelegt (als CLI-User) → Trigger setzte Status `Offen`, Formel `Loeschanfrage_Faellig_am__c`
  = `2027-01-18` (+30d korrekt), Consent = `Einwilligung_widerrufen` (AK1/AK2 live belegt).
  Datensatz danach gelöscht.
- **`sf data create record --values` will key=value-Paare in EINEM Flag** (space-separiert),
  kein JSON, nicht mehrere Flags — sonst „Malformed key=value pair".
- **E2E/Playwright-Spec (AK7 DPO-Listen) ist Test-Artefakt → Tester-Agent** (AGENTS.md:
  Playwright-Skripte = Tester-Domain, Developer-SOUL: „Playwright out of scope").
  Form-Referenz: `tests/e2e/SCRUM-378_lead-nachfassliste.spec.ts`; Fixture braucht DPO-Test-User
  mit `SCRUM544_Loeschanfrage`-PS (Read reicht für die Listen).
- **Org-Schritte für @devops-agent/PO (Design §5):** S1 `System.schedule` (Cron-Vorschlag
  `0 0 1 * * ?`), S2 Feldhistorie-Check P-1 (AK5-Voraussetzung), S4 Report-Ordner-Sharing für DPO.

## Review-Checkliste für mich (PR-Review später)

- AK8-Negativ-Sonde vorhanden + falsifizierbar (runAs ohne PS, `isAccessible()==false`)?
- PII-Liste + Placeholder (O-1) von PO/DPO bestätigt?
- Deal-Zuordnung (O-2) von PO bestätigt?
- Tests decken alle 8 AK ab (Batch-Test + E2E für DPO-Listen)?

## Tester-Notizen (SCRUM-544 Testphase, ab 2026-12-19)

- **Worktree:** /home/fino/Desktop/SoftwareProjects/Salesforce/wt-scr544, Branch
  feature/SCRUM-544-dsgvo-loeschprozess (4986df6). Shared Checkout: nicht angefasst.
- **Tooling-Befund (gemessen 2026-12-19):** `sf data query -t` UND REST
  /services/data/v62.0/tooling/query liefern fuer Report, CronTrigger und Folder
  INVALID_TYPE ("sObject type not supported"). ApexClass + FieldDefinition via -t
  funktionieren. Org-API-Version: v68.0 (aus ApexClass-URL). Konsequenz:
  Report-Ids fuer E2E-Navigation nicht per SOQL ermittelbar -> UI-Probe noetig.
- **AK8-Kandidaten (gemessen):** 3 aktive Standard-Platform-User OHNE SCRUM544-PS:
  scr527.mgrb / scr527.repa1 / scr527.repb1 @resourceful-bear-6f1u4j.com
  (SCRUM-527-Fixtures). PSA-Read-back: 9 Zeilen — nur CLI-User
  (devops-agent@cline.test) + menschlicher Test-Account haben SCRUM544/531-PS.
- **fls-check.sh Contact Loeschanfrage_Datum__c:** "Sichtbar fuer
  devops-agent@cline.test" — PS-Zuweisung wirkt.
- **Developer-Suite (ContactErasureBatchTest, 12 Methoden) gelesen:** deckt
  AK1-6+8 + VR + Scheduler + Idempotenz + Bulk(270). Meine Regression ist
  unabhaengig (eigene Klasse). [KORREKTUR spaeter: AK8 laeuft NICHT gegen
  einen echten Org-User, sondern gegen einen synthetischen Test-User —
  Grund + finales Setup im Eintrag "CI-Hygiene-Gate-Befund + AK8-Umbau"
  unten.]
- **Haus-Patterns aus dem Developer-Test uebernommen (belegt):** User-Insert
  nur mit en_US + America/Los_Angeles; geschlossener Case braucht Ursache__c
  + Customer_Satisfaction__c; executeBatch bei QueryLocator > 1 Chunk verweigert
  -> kleine Fixtures oder direct drive; AFTER-Trigger-Updates über frisches
  sObject; LastName-Placeholder 'GELÖSCHT'.
- **AK8-Metadaten-Befund (gemessen 2026-12-19, FieldPermissions via
  fls-check-Kette):** Alle 8 Anfragede-Felder + MarketingConsentStatus__c
  werden NUR von Permission Sets gewaehrt (SCRUM544_Loeschanfrage,
  SCRUM544_Loeschanfrage_Write, Agent_Field_Access, AncCrmIntegrationUser;
  Consent zusaetzlich SCRUM531_*). KEIN Profil hat einen Eintrag.
  Agent_Field_Access ist nur CLI-User + menschlichem Test-Account zugewiesen
  (2 Zeilen); scr527-Fixtures tragen nur SCRUM529-PS + X00e1a000000MWa8AAG.
- **AK8-Befund Test-Kontext-SOQL (gemessen, 2 Laeufe):** runAs(scr527.mgrb)
  in der Testklasse: Describe-Flags alle false (konsistent zu Metadaten),
  ABER Apex-SOQL SELECT Loeschanfrage_Datum__c lieferte den Wert zurueck
  (Owner=ziel, damit Sharing raus). Reproduktion ausserhalb des Test-
  Kontexts nicht moeglich (runAs nur in Tests; Negativ-User ohne CLI-/
  UI-Session/Credentials). Haus-Design T1 (SCRUM531FlsTest) assertt
  bewusst nur Describe-Flags — konsistent mit diesem Befund. Wertung im
  Jira-Report: Observations-Footnote, kein Defekt-Nachweis.
- **Feldhistorie (P-1/S2, gemessen):** IsFieldHistoryTracked=false fuer alle
  8 in FieldDefinition gelisteten PII-Felder (Phone, Fax, Mobile-, Home-,
  Other-, Assistant-Phone, Email, Birthdate). FirstName/LastName + alle
  Mailing*/Other*-Adressfelder fehlen in der FieldDefinition-Enumeration
  (88 Contact-Felder total, done=true) — deren Tracking-Status per API nicht
  messbar. FieldHistoryArchive in der Org NICHT abfragbar (INVALID_TYPE,
  bestaetigt) -> keine lesbare Historie ueber die API.
- **Tooling-Grenzen dieser Org (gemessen):** INVALID_TYPE fuer Report,
  CronTrigger, Folder, FieldPermissions (beide Endpoints), FieldHistoryArchive.
  Funktioniert: FieldDefinition, ApexClass (-t), PermissionSetAssignment
  (standard), FieldPermissions via Standard-Endpoint mit Parent-Relationship
  (fls-check-Kette, Zeile 38-39).
- **sf data update/delete record:** Flag ist -i/--record-id (NICHT -r).
- **CI-Hygiene-Gate-Befund + AK8-Umbau (gemessen, 2026-12-19):** Die erste
  FLS-Testversion (SCRUM544FlsNegativTest) nutzte `@isTest(SeeAllData=true)`
  + Username-SOQL auf den echten Org-User scr527.mgrb. Das verletzt das
  blockierende CI-Gate `scripts/test-hygiene-gate.py` (Step "No SeeAllData,
  no fixed users in new test code"; Runs 50515622342/50516842390 rot) —
  org-abhaengige Tests lassen das Prod-Org-Drift-Gate rot (SCRUM-477/478).
  **Umbau aufs Haus-Modell SCRUM449OpportunityRiskFlsTest** (im Gate als
  HOW_TO_FIX verordnet): synthetischer Standard-User IM Test angelegt (kein
  SeeAllData, kein fester Username in SOQL). NEGATIV: runAs ohne PS -> alle
  8 Anfragede-Felder + Consent-Feld isAccessible/isUpdateable=false (AK8).
  POSITIV (DoD-Paar): SCRUM544_Loeschanfrage_Write zugewiesen -> alle 8
  accessible, 7 regulär updateable; das Formula-Feld
  Loeschanfrage_Faellig_am__c ist berechnet, nie updateable. PSA-Insert
  ausserhalb runAs (MIXED-DML-Hauslehre). **Damit ist der fruehere Plan
  "AK8 gegen echten Org-User scr527.mgrb" (oben, Zeile ~178) ersetzt** —
  das Gate verbietet org-abhaengige User-Abfragen; runAs gegen den
  synthetischen User erzwingt echte Plattform-FLS (kein Metadaten-Lesen).
  Ob ECHTE Benutzer das PS tragen = Release-Readback (scripts/fls-check.sh),
  kein Test.
- **Feld-Referenz-Fallstricke (gemessen):** In `List<Schema.SObjectField>{...}`
  braucht ein Custom-Feld das SObject-Praefix (`Contact.Loeschung_Ausgefuehrt_Am__c`);
  ein blosser Name -> Deploy-Fehler "Variable does not exist" (Zeile im
  ComponentFailure). In SOQL-Strings hingegen ohne Praefix.
- **E2E-Report-Ids + Render-Format:** Report-Ids via
  `GET /services/data/v68.0/analytics/reports` (+ /describe) — Tooling-SOQL
  auf Report ist INVALID_TYPE (s.o.). Lightning rendert Datum als
  DD.MM.YYYY zero-padded ("18.01.2027") — ISO-Segmente unverändert
  uebernehmen, nicht via Number() (entzero-padded).
- **Finale Testphase (gemessen):** Apex 9/9 gruen (Regression 8 + FLS 1),
  E2E 2/2 gruen (37.0s), Hygiene-Gate gruen (--base origin/master, 6
  Klassen), CI am Head dd9a959 gruen. Handoff an DevOps (Deployment).

## Rev 2 — User-Entscheidungen O-1/O-2/O-4 (2026-12-19, Jira 24842) — Messbefunde Architekt

Alle Messungen read-only gegen Test-Org (describe) + Repo `origin/master` @ c2611bc:

- **5 neue PII-Felder existieren und sind alle `nillable=true`** (gemessen per
`sf sobject describe -s Contact`): `Title` (string), `Description` (textarea),
`Firmen_Telefonnummer__c` (string), `Additional_Comment__c` (string),
`Detailed_Comment__c` (string) → koennen alle geleert werden, kein Placeholder noetig.
`LastName` bleibt `nillable=false` → Placeholder „Geloescht" (User woertlich —
AENDERUNG gegen merge-Stand-Konstante `GELoescht` in ALL-CAPS).
- **`OpportunityContactRole`** (gemessen): queryable=true, Felder `ContactId` (reference),
`OpportunityId` (reference), `Role` (picklist), `IsPrimary` (boolean) → OCR-basierter
Blocker-Check (O-2) ist SOQL-faehig: `Opportunity.IsClosed=false` ueber Relationship.
- **`MarketingConsentLog__c`** (gemessen): queryable=true, Felder `Contact__c` (reference),
`Old_Status__c` (string), `New_Status__c` (string), `Change_Type__c` (picklist).
- **`MarketingConsentDate__c`** (date, nillable) + **`MarketingConsentSource__c`** (picklist,
nillable) existieren auf Contact — `guardRegrant` vergleicht genau diese beiden.
- **Consent-Picklist-Werte exakt 4** (gemessen): `Keine_Einwilligung`,
`Einwilligung_erteilt`, `Einwilligung_widerrufen`, `Einwilligung_abgelaufen` —
Spiegelfelder `Loeschanfrage_Consent_Vorher__c` kann diese Werte 1:1 annehmen.
- **`guardRegrant` hat KEINEN Bypass** (Repo c2611bc, MarketingConsentLogHandler.cls):
`SYSTEM_CHANGE` (public static, transaction-local) steuert NUR `Change_Type__c`
('Automatisch'/'Manuell') im Log-Eintrag, NICHT den Guard. Restore auf
`Einwilligung_erteilt` aus `widerrufen`/`abgelaufen` bei unveraendertem Datum+Quelle
loest addError aus → O-4 brauchte das scoped Flag `SYSTEM_RESTORE` (ADR-7 Rev 2).
- **Warum Speicher-Feld statt Log-Derivation:** `Loeschanfrage_Datum__c` kann rueckdatiert
sein (Eingangsdatum, keine VR gegen Vergangenheit) → `CreatedDate >= Datum`-Matching
findet die Widerruf-Log-Zeile nicht eindeutig. Das Speicher-Feld ist deterministisch.
- **Tooling-Quirk (gemessen):** `FieldDefinition` hat in dieser Org KEINE Spalten
`Required`/`Trackable`/`IsFieldAuditTrailed` (jeweils „No such column");
`EntityDefinition.QualifiedName` wurde in einer Query als „No such column" abgelehnt.
Zulaessig + belastbar war stattdessen `sf sobject describe` (nillable/type/picklist-
values) — fuer alle Rev-2-Fakten verwendet. FieldDefinition nur fuer
DeveloperName/Label/DataType mit EntityDefinition-Filter, wenn noetig.
- **Design-Revision-Branch:** `feature/SCRUM-544-rev2-dsgvo-entscheidungen` (off
`origin/master` @ c2611bc). Developer implementiert von hier aus; PR base master.

## Developer — Rev-2-Implementierung (2026-12-19)

- Branch `feature/SCRUM-544-rev2-dsgvo-entscheidungen`, Commits: `ca87cfb`
  (Phase A: Feld + PS + Manifest), `e666762` (Phase B: Automation + Tests),
  Folge-Commit Firmen_Telefonnummer-Korrektur (s.u.).
- **MEGA-BEFUND (gemessen 2026-12-19, `sf sobject describe -s Contact`):**
  `Firmen_Telefonnummer__c` ist ein **Formelfeld** (`Account.Phone`, aus
  SCRUM-405) — `createable=false`, `updateable=false`. Apex-Compile-Fehler
  „Field is not writeable" beim Seed/Update. **Ein Leeren ist technisch
  unmöglich.** Die O-1-Entscheidung (24842)-listet das Feld mit — die
  Implementierung nimmt es aus PII_FIELDS/Seeds/Asserts heraus (24 statt 25
  Felder) und eskaliert an den Architect: Wert stammt aus dem Account
  (wird nicht anonymisiert); Optionen: (a) Akzeptieren dass der Wert
  bestehen bleibt, (b) Formelfeld-Änderung in SCRUM-405 (z.B. blank wenn
  Loeschanfrage_Datum__c gesetzt), (c) User-Rückfrage. Die übrigen 4 neuen
  Felder (Title, Description, Additional_Comment__c, Detailed_Comment__c)
  sind gemessen nillable + schreibbar und werden geleert.
- Phase A deployed (Validate `0AfWU00000e4Z1l0AE` grün, 1/1 Test; Deploy
  Changed: Feld + 3 PS). Feld-Readback: `Loeschanfrage_Consent_Vorher__c`
  exists=True, type=picklist, createable=True.
- Phase B: Validate `0AfWU00000e4ZOL0A2` GRÜN (23/23 RunSpecifiedTests),
  deployed (9 Klassen Changed). Org-Testlauf `707WU00001bfZit`:
  Outcome **Passed**, 30 Tests (Batch-Test, Regression, FLS-Negativ,
  SCRUM531MarketingConsentTest — 531-Guard mit SYSTEM\_RESTORE=false grün).
- Validate-Fehler 1. Runde (behoben, Commit `30cdb3f`):
  (a) „Field is not writeable: Contact.Firmen\_Telefonnummer\_\_c" →
  Formelfeld, s.o.;
  (b) SObjectException „without querying Contact.Title" → Readback-Queries
  der affected Tests um die 4 neuen Felder erweitert;
  (c) ac4c: Loeschung\_Ausgefuehrt\_Am\_\_c ist DateTime (Org-Messung) →
  Assert notNull statt Date.today().
- S2-Feldhistorie-Probe (erneuert, 2026-12-19): Probe-Kontakt mit
  Title/Description/Additional\_Comment\_\_c/Detailed\_Comment\_\_c 2×
  geupdated → ContactHistory **0 Zeilen** für den Kontakt; Probe-Kontakt
  danach gelöscht. Muster wie 24834.
- PSA-Readback (Tooling-Query, Standard-SOQL PermissionSet.DeveloperName
  existiert NICHT — „No such column"): 6 Zuweisungen —
  SCRUM544\_Loeschanfrage + \_Write + Agent\_Field\_Access je an
  devops-agent und Meerwais Osmani. fls-check.sh: neues Feld sichtbar für
  devops-agent@cline.test.
- PR #290 eröffnet (Base master). CI-Run `50527866599` (Head `30cdb3f`)
  zum Handoff-Zeitpunkt: Smoke/Jobs liefen, Lint advisory pending.
- Restore-Test-Falle (SCRUM-459-Haus-Befund): In-Memory-`update c` schreibt
  ALLE gecachten Felder zurück — der alte Consent-Wert ('erteilt') würde
  den 531-Guard auslösen. Test nutzt daher ein FRISCHES Teilobjekt für den
  Rückzug.
- Edge-Fall Handler: Anfrage+Rückzug in EINER Transaktion → Restore aus
  `preConsent` (Old-Wert), nicht aus dem noch leeren Speicher-Feld.

## Prod-Release-Halt 20.12.2026 — Fix: Fixture-Länderwerte (DevOps 24877)

- Befund (24877): nächtliches Prod-Drift-Gate (Run 50596664965, master@33de303,
  20.12. 08:21 UTC) — Check-only-Validierung gegen Prod-Org komponenten-seitig
  sauber (1138 Komponenten, 0 Fehler), aber 13 Apex-Testfehler, alle aus 544:
  ContactErasureBatchTest (8 Methoden) + SCRUM544LoeschanfrageRegressionTest
  (5 Methoden). Identisch: FIELD_INTEGRITY_EXCEPTION „There's a problem with
  this country … Please select a country/territory from the list of valid
  countries“ beim Contact-Insert der Fixtures — Wert 'Deutschland'.
- Messungen (20.12., Developer):
  - Test-Org akzeptiert JEDE Zeichenkette für MailingCountry/OtherCountry
    (anonyme Sonde: 'Deutschland', 'DE', 'Germany', 'XYZInvalid' — alle
    ACCEPTED, je Contact insert+delete). → In Test-Org ist keine Länder-
    validierung aktiv; Test-Org kann den Wert nicht differenzieren.
  - Repo-Konvention: 9 Fixtures in master-Testklassen nutzen
    Country/BillingCountry = 'Germany' (SCRUM536RedistributionTest x4+x2 'Italy'
    , SCRUM536AbsenceSkipTest, SCRUM536FairDistributionFlsTest x2,
    SCRUM529AccountDataQualityTest BillingCountry); 12 SCRUM536/529-Klassen
    existierten auf dem Run-Commit 33de303 (git ls-tree).
  - Fehlerliste des Drift-Runs 50596664965 = exakt 13, alle 544/'Deutschland'
    → alle 'Germany'-Fixtures haben das Prod-Validate PASST → 'Germany' ist
    Prod-gemesser (nicht nur convention).
- Fix (Branch fix/SCRUM-544-prod-country-values, Basis origin/master ea88bf6):
  4 Zeilen — ContactErasureBatchTest Z89/Z94, SCRUM544LoeschanfrageRegressionTest
  Z90/Z95: 'Deutschland' → 'Germany' (MailingCountry + OtherCountry).
  Anonymisierungs-Assertions (AK3: Felder bei Löschung geleert, assertEquals
  null) UNVERAENDERT — nur der eingetragene Fixture-Wert ändert sich (auflage
  aus 24877 eingehalten).
- Verifikation: beide Klassen in Test-Org (Ergebnis im PR-Kommentar/CI).
- Prod-ReMessung: nächster nächtlicher Drift-Gate-Lauf auf master nach Merge —
  24877 verlangt ihn vor dem gebündelten Release (541+542+544) ohnehin.

## State-Ebene: Prod-Messung 24885 + Kombinations-Entscheidung (20.12., 2. Runde)

- Messung (DevOps 24885, read-only gegen Prod 00Dg500000DkTtzEAF):
  MailingCountry/MailingState/OtherCountry/OtherState durchgängig `string`,
  picklist: false, Werteliste 0 — die Validierung stammt aus dem Plattform-
  Territory-Modell und ist über Metadaten nicht enumerierbar. Prod-Live-Daten:
  US-Staaten im Einsatz (Contact-Zeilen: (United States, North Carolina),
  (United States, Kansas, United States, Kansas), (United States, California);
  Account Billing: 8 US-Staaten). 'Germany' kommt in keinen Prod-Daten vor —
  und es ist kein valider State für 'Germany' beobachtbar.
- Entscheidung (Empfehlung 24885, Entscheidung bei Developer): Fixture-
  Kombination (United States, California) für Mailing- UND Other-Adresse —
  Werte mit Prod-Datenbeleg; Test-Org akzeptiert alles (gemessen); AK3-
  Assertions (State vor Löschung ungleich null, danach null) UNVERAENDERT.
  Geändert: 8 Zeilen — 4× Country 'Germany' → 'United States', 4× State
  'Testbundesland'/'Testbundesland 2' → 'California'.
- Caveat (aus 24885): Prod-Zeilen könnten älter sein als die Territory-
  Validierung — das bindende Gate bleibt der nächtliche Drift-Lauf auf master
  nach Merge. Kandidaten-Probing (10 Werte × ~50 min/Lauf) von DevOps als
  unpraktikabel verworfen.

## Bulk-Methode DUPLICATES_DETECTED (CI #1251) — Fix via DuplicateRuleHeader (20.12., 3. Runde)

- Befund (User, 20.12., Bezug CI #1251 = Run 50646862916 auf master ddfb3c9):
  Prod-Validierung abgebrochen nach 945/1045 Tests (Timeout, siehe 24891); von den
  gelaufenen 544-Methoden: 12 passed, 1 Fehler — ContactErasureBatchTest.
  bulk_270Contacts_chunkedExactly: DUPLICATES_DETECTED, row 200.
- Ursache (Builder gemessen): piiContact() seedet 270 Zeilen mit IDENTISCHEM
  FirstName, sechs Telefonnummern, beiden Adressblöcken (Straße/Ort/State/PLZ/
  Country), Birthdate, Title, Description — nur LastName/Email variieren. Die
  Prod-Fuzzy-Duplicate-Rule matcht auf den gemeinsamen Feldern (Haus-Muster
  SCRUM-526: Test-Org grün ≠ Prod-Validate grün).
- Fix (Haus-Muster SCRUM-497/523/526/538, Commit 305c7e9 in
  GroupRollupServiceTest): NICHT `Database.insert(..., new
  Database.DuplicateRuleHeader(...))` — dieser Typ existiert in Apex NICHT
  (Deploy-Fehler „Invalid type", gemessen). Richtig ist `Database.DMLOptions`
  mit `dml.DuplicateRuleHeader.allowSave = true` (Helper `allowSaveOptions()`),
  dann `Database.insert(contacts, allowSaveOptions())`. Bleibt EIN Bulk-Insert
  (Haus-Bulk-Regel: eine Trigger-Invocation unverändert); Assertions
  unverändert. SCRUM-538 hatte exakt denselben Fehler („DUPLICATES_DETECTED,
  first exception on row 200") bei einem 2000-Blatt-Bulk-Insert.
- Verifikation: Test-Org-Deploy + RunSpecifiedTests (Ergebnis in PR/CI). Prod-
  Nachweis per User-Anweisung über scripts/release-deploy.py-Validierung
  (RunSpecifiedTests, gescope — gemessen 538: 60 Tests in 5 min), NICHT über
  einen neuen Drift-Gate-Lauf; das Script deployt nur von origin/master, der
  Nachweis erfolgt also nach dem Merge.
