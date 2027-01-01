# SCRUM-587 — Notizen (Architect)

Hart erkämpfte Befunde, damit sie eine Verdichtung überlebt. Stand: 2027-01-01.

## Repo / Org-Stand (gemessen)
- `origin/master` @ **d7da1c0** — Survey-Basis für alle „existiert schon"-Aussagen.
- `Delivered_Device__c` existiert (SCRUM-564, released 27.12.2026 Prod-Bündel):
  Felder `Customer__c` (Lookup Account, required, deleteConstraint Restrict),
  `Delivery_Date__c` (Date), `Product__c`, `Serial_Number__c` (unique).
  Test-Org: **4 Datensätze**, Customer/Delivery_DATE gefüllt (DLV-0001..0004).
- `Feiertag__c`: Felder `Datum__c`, `Bezeichnung__c`; OWD **Read**;
  **0 Datensätze in Test-Org (gemessen 2027-01-01)** — Frist-Feiertagsanteil ohne Fixture
  nicht beobachtbar.
- Test-Org aktive User: 11, davon echt nur **Meerwais Osmani** + **devops-agent**
  (beide System Administrator) + 3 Test527-Fixture. Profile: 41, nur Standardsätze.
  → Rollen-ACs nur mit Fixture-Usern prüfbar.
- `AccountTeamMember`: **not supported** in Test-Org (erneut gemessen, wie 25.12.2026).
- `Network`/`Site`: not supported ⇒ **kein Experience Cloud** in dieser Org.
  „Customer page" = Account-Record-Seite (Related List), kein Portal.
- Alle Test-Org-Accounts Currently Owner = Meerwais Osmani (005WU000017tBhRYAU).
- `UserRole`-Spalte auf User nicht querybar (`No such column 'UserRole'`), auch nicht
  `UserRole_id` — Rollen-Zuordnung ist über diesen Weg nicht messbar.

## Wiederverwendbarer Code (nicht neu schreiben)
- `RecallDeadlineService.isWorkingDay(Date)` und `.deadlineFrom(DateTime, Integer)` —
  public static, generisch, in Prod seit 27.12.2026. **Direkt verwenden**, keine dritte Kopie
  der Epoch-Anchor-Wochentagslogik (1970-01-01 = Donnerstag, `Math.mod(offset,7)`).
- Feiertags-Laden: Haus-Pattern `KontingentService.loadHolidays` /
  `RecallDeadlineService.holidays()` — ein Query `WITH SYSTEM_MODE`, lazy pro Lauf.
- Sharing: `EinsatzSharingService` (565) — `buildShare`/`insertShares`, `RowCause.Manual`,
  `Database.insert(..., false, System.AccessLevel.SYSTEM_MODE)`, `allOrNone=false`.
- „Nie zweimal"-Flag: `Recall_Customer__c.Reminder_Sent_At__c` (564).
- Report-Gate-Feld: `Is_Open__c` Formula-Checkbox, Report-Filter `equals True`
  (Haus 467/520/531 `MarketingConsent_Expiring_30D__c`).
- RunAs-Testshape: `AccountVisitInfoTest` (560) — User+PSA in `@testSetup`,
  Business-DML **innerhalb** `runAs`.
- Related List auf Account: `Account-Account Layout.layout-meta.xml`
  (`Monatsabschluss__c.Account__c`, `Realignment_Move__c.Account__c`).
- Monat+Grund-Gruppierung: `SCRUM550_Monatsreport_Servicestunden.report-meta.xml`
  (zwei flache `groupingsDown`, Datumsgruppierung mit `dateGranularity`).

## Haus-Regeln, die hier entscheidend waren
- **Trigger-/Service-DML läuft im FLS-Modus des agierenden Users** (459/505, in 564 verifiziert):
  jede PS, die einen Schreibpfad auslösen kann, braucht Edit-FLS auf JEDEM geschriebenen Feld.
  Deshalb `SCRUM587_Service_Entry` mit Edit-FLS auch auf `Arrival_Date__c`, `Deadline_At__c`,
  `Decided_At__c`, `Decided_By__c`, `Account__c`.
- Deploy/Validate erzwingt **MIXED_DML nicht** — grüner Deploy ist kein Beweis (550).
- `required=false`-Lookup ohne `fieldPermissions`-Eintrag ⇒ Smoke-Job rot, Apex-Gate übersprungen
  (550). Pflicht-Felder sind ausgenommen (Plattform verweigert Entries; fls-gate exempted).
- Layout-Placement explizit: 577 war stumm, 578 fiel im Review auf.
- Report ohne `timeFrameFilter` erbt „Current FQ" und blendet Zeilen **stumm** aus (572).
- Gruppierungsfelder nicht in `<columns>` (Deploy rejected, 467/520/550).
- OWD ist nicht source-persistierbar ⇒ Org-Step + Read-back.
- Report-/Ordner-Sharing ist kein Source-Artefakt (394).
- FlexiPage RecordPage ohne Record-ID tut nichts (460).

## Design-Entscheidungen (Kurzform, Details in SCRUM-587-design.md)
- Objekt `Device_Return__c`, AutoNumber `RET-{0000}`, OWD **Private**.
  Abweichung von 564 ADR-4 (dort ReadWrite) bewusst: 587 braucht keine Cross-Owner-Writes,
  wohl aber „Vertrieb fremder Account sieht nichts". Nicht still semantisiert — steht als
  Carry-forward-Absatz im Design-Doc.
- Apex, kein Flow (ADR-1).
- „Nur Geräte dieses Kunden" = **Save-Guard**, kein Lookup-Filter (Lookup-Filter kann nicht
  gegen ein Feld des Ursprungssatzes prüfen). LWC-Picker = offener Punkt O-2.
- Rollen-Diskriminator = neues PS `SCRUM587_Serviceleitung` + PSA-Guard (Abgrenzung zu 467:
  dort dasselbe PS für beide Gruppen ⇒ AC unerfüllbar; hier zwei verschiedene PS).
- `Late__c`/`Overdue__c`/`Is_Open__c` als Formula (read-only, kein Schreibpfad, keine Edit-FLS).
  Kein Delivery-Date-Snapshot (würde bei korrigiertem Lieferdatum still falsch).
- `Storniert` und `Entschieden` sind terminal, kein Reopen (widerspricht „can no longer be
  changed").

## Developer-Befunde (SCRUM-587 Build)
- **@TestSetup-Statics überleben NICHT in die Testmethode** (gemessen 2027-01-01 mit
  Assert-Probe: `svcUserId=null` obwohl makeData den User insertete und das Record
  überlebt: `users=2`). Fixture-User deshalb in der Methode per LastName neu queryen
  (`userByTag`). Die Haus-Formel „User+PSA in @testSetup" braucht also Re-Query, nicht
  static carry-over.
- Business-Seeds (Account/Device) gehören NICHT in @TestSetup: Setup-DML (PSA) +
  Non-Setup-DML (Account) in einer Transaktion → MIXED_DML_OPERATION (gemessen).
  Seeds in die Testmethode (`seedFixtures()`), dort gibt es keine Setup-DML.
- `Delivered_Device__c` verlangt `Product__c` (564-Guard „Product is required") —
  Device-Fixtures brauchen einen Product2.
- PS: `modifyAllRecords=true` erzwingt `allowDelete=true` (Deploy-Fehler wörtlich:
  „depends on permission(s): Delete"). PO-CRUD sagt „kein Delete" → Serviceleitung
  bekommt viewAll=true, modifyAll=false. Folge im PS-Kommentar dokumentiert.
- Unbehandelte Exception im Trigger (SecurityException) kommt als DmlException-wrapper
  an; der Inner-Text steckt in der CAUSE-Kette, nicht nur in getMessage().
- `Test.startTest/stopTest` nur EIN Paar pro Methode (zweites Paar → FinalException
  „Testing already started", erneut gemessen). Beide Batch-Läufe des „nie zweimal"-Tests
  in EIN Paar.
- Batch-QueryLocator muss JEDES Feld selecten, das processChunk anfasst (`Name` für die
  Task-Description — SObjectException ohne es).
- `assertManagerOnly` muss den ENTSCHEIDUNGS-TYP prüfen: späte Ablehnung ist für jeden
  Service-Mitarbeiter offen (AC5). Erste Fassung blockierte sie — der Test fing es.
- Text-Felder brauchen `<length>255</length>` (Deploy-Fehler „length must be specified"),
  Lookup-Felder immer `<referenceTo>` + `<relationshipName>` — auch User-Lookups.
- Repo-Write-Guard verlangt `<defaultValue>false</defaultValue>` bei Checkbox-Feldern;
  Formula-Checkboxen kommen ohne defaultValue durch.
- Report-Typ-Referenz im Report bekommt `__c`-Suffix, der reportType-Dateiname nicht.
  Report-Sortierung = `<sortColumn>`/`<sortOrder>`, Feldtoken `Objekt__c$Feld`.
- `RecallDeadlineService`: `isWorkingDay(Date)`, `deadlineFrom(DateTime, Integer)` →
  23:59 des n-ten Arbeitstags; Feiertags-Cache via `holidays()`.
- 17 Felder gebaut (Design-Tabelle), Design-Kommentar nennt 16 — Tabelle maßgeblich.

## Stand (2027-01-01, Developer)
- Deployed in Test-Org: Objekt+17 Felder+2 ValRules, 7 Apex-Klassen+Trigger, 5 PS,
  Tab+Layout, Related List in allen 4 Account-Layouts, Report-Typ+2 Reports.
- Tests: Org-Run „Tests Ran 27, Pass Rate 100%" (Core/Role/Deadline/Fls; Finale
  Deadline-Rerun nach Scheduler-Test: 5/5).
  Coverage-Vollsuite: Guard 93%, ApprovalGuard 100%, Batch 97%, DeadlineService 100%,
  Scheduler 100%, Sharing 100%, Trigger 100%, Handler 95%.
- PS-Zuweisung: 10/10 (5 PS × devops-agent + Meerwais Osmani), per PSA-Query read-back;
  `scripts/fls-check.sh Device_Return__c Decision__c` → „Sichtbar für devops-agent".
- Org-Step erledigt: `System.schedule('SCRUM-587 DeviceReturnDeadline', '0 0 7 * * ?',
  new DeviceReturnDeadlineScheduler())` — Read-back: 2 Jobs um 07:00 (564 + 587),
  State WAITING. Prod-Org: @devops-agent beim Release.
- Offene Org-Steps (Design, für DevOps/PO): OWD-Read-back Private, Lightning-Platzierung
  Related List, Report-Ordner-Sharing.

## Review-Fixes (PR #327 abgelehnt, 2027-01-01)
- AC2 über Benutzergrenzen: `DeviceReturnGuard` → `without sharing` — die
  Eindeutigkeits-Invariante muss JEDE offene Rücksendung sehen (OWD Private).
  FLS bleibt wirksam und ist erfüllt (Device__c required/FLS-exempt, Is_Open__c
  in allen PS readable). `Delivered_Device__c` OWD = ReadWrite (object-meta
  gemessen) → die Device-Query im with-sharing Handler ist unproblematisch.
- `SCRUM587_Service_Entry`: viewAllRecords=true (ADR-7 / PO-CRUD: Prozess
  teamübergreifend — A meldet an, B prüft).
- Neue Tests: `ac2_duplicateBlockedAcrossUsers` (svc vs. svc2),
  `lateAndOverdueFlagsArePositive` (Late positiv, Overdue positiv, terminal
  negativ). Org-Run: Tests Ran 30, Pass Rate 100%, Coverage unverändert ≥93%.

## Tester (SCRUM-587 Testlauf, 2027-01-01)
- Eigener Apex-Run (RunSpecifiedTests, 4 Klassen): **30/30 Pass, 100 %**,
  testRunId `707WU00001eIF4q`, 22:05 UTC, Org Test-Org (devops-agent@cline.test).
  Beleg-Datei: Repo-Root../scratch-587-apex.json (untracked, nicht committen).
- Dummy-Assert-Suche in den 4 Klassen: kein `assert(true)`-MusterTreffer
  (grep), Assert-Dichte: Core 35 / Deadline 19 / FLS 11 / Role 12.
- E2E-Pattern-Haus: Seed via tests/e2e/scr587-e2e-seed.apex (sf apex run --file),
  Report-UI-Pattern nach SCRUM-434 (iframe lightningReportApp, Tabelle lesen,
  SOQL-Ground-Truth), Record-Seite nach SCRUM-576 (openRecordPage, Viewport
  1280x2400, Related-Lists auf Tab "Related").
- AC-Zuordnung Test-Evidenz: AC1-7,10 = Apex (Core/Role/Deadline/Fls, eigener
  Run); AC8 = E2E Related-List DOM; AC9 = E2E Report-Render + SOQL-Abgleich.
  AC5/6/10 UI nicht moeglich (beide echte User halten alle 5 PS, kein drittes
  License) — rolespezifische Zeilen laufen als runAs-Evidenz.
- Report-IDs NUR ueber Standard-SOQL (`SELECT Id FROM Report WHERE
  DeveloperName LIKE ...`, Haus 562): Tooling-SOQL UND REST tooling/query
  liefern beide INVALID_TYPE fuer 'Report' (zweifach gemessen 2027-01-01).
  Offene_Ruecksendungen = 00OWU00000SVdY12AL, Nach_Grund = 00OWU00000SVdY22AL.
- Report-Definitionen read-back (retrieve): Offene = Filter Is_Open__c equals 1,
  sortColumn Notification_Date__c Asc, timeFrame bis 2099-12-31 (Design-Kern
  erfuellt). Nach_Grund = groupings Month(Notification) + Reason; die zweite
  Gruppierung traegt dateGranularity=Day auf einem Picklist-Feld — harmlos
  (Feld ist kein Datum), nicht beanstandet.
- OWD Device_Return__c: Source-object-meta sharingModel=Private (Design-Kern);
  Org-Seite nicht per SOQL lesbar — Org-Read-back bleibt DevOps-Step.
- Seed-Fakten (gemessen): DLV-0002 Lieferung 25.11.2026, DLV-0003 05.12.2026,
  DLV-0004 26.11.2026; Fixture RET-0001 (open, late F), RET-0002 (open, late T,
  ovd T), RET-0003 (Storniert, closed). Time.valueOf existiert NICHT in Apex —
  Time.newInstance(h,m,s,0).

## Tester — Ergebnis (2027-01-01, Finale Run)
- E2E --all: **3/3 passed** (Run 23:14, Log .e2e-run/logs/...-231413.log),
  Smoke 2/2 davor gruen. Cleanup gemessen: Device_Return__c = 0 nach Lauf.
- AC8 Befund: Inline-Sektion der Account-Seite rendert die Spalten
  Status/Notification date/Reason/Late/Action — die Overdue-Spalte fehlt dort,
  obwohl das Org-Layout sie im relatedLists-Feldkopf fuehrt (Org-Read-back
  identisch zum Repo). In der dedizierten Related-List-Ansicht
  (/lightning/r/Account/<id>/related/Ruecksendungen__r/view) stehen alle
  Spalten inkl. Overdue. Spec massgeblich die View-Ansicht; Inline-Sektion
  nur Schritt + Late. Befund an DevOps/PO gemeldet (Spaltenlimit der
  Inline-Sektion ist Platform-Verhalten, kein Repo-Fehler).
- AC9a Befund: AutoNumber vergibt nach Fixture-Loeschung keine Nummern neu
  (RET-0013/14 statt RET-0001/02) — Specs duerfen Fixture-Namen nicht
  hardcoden, Zeilen ueber Inhalt identifizieren. Sort-Caption im Report-Grid:
  "Sorted by Notification date, oldest-to-newest Ascending" = AC9-Sortierung.
- Related-List-Heading-Label ist "Ruecksendungen (N)" (Objekt-Label-Plural,
  kleines r) — Regex case-insensitive, sonst 0 Treffer (kostete einen Lauf).
