# SCRUM-553 Notizen (Architect) — hart erkämpfte Befunde

- Survey-Basis: origin/master @ 8d700dc (fetch 23.12.2026). Worktree: ~/.hermes/profiles/architect-agent/cache/scratch/wt-scrum-553, Branch feature/SCRUM-553-demo-reservation.
- Test-Org read-only gemessen 23.12.: Demo_Devic__c = 0, Loan_Record__c = 0 (Fixtures nötig, "0" ist kein Nachweis).
- SCRUM468_Writeoff zugewiesen: Meerwais Osmani + devops-agent (PermissionSetAssignment). → AC4-Diskriminator in Test-Org vorhanden.
- Demo_Reservation__c existiert nicht (Query INVALID_TYPE) — Name frei.
- Loan-Datumsfelder sind required=false (Haus: Guard erzwingt mit addError). required=true blockiert fieldPermissions-Deploy (SCRUM-505 gemessen) + fls-gate exempted required.
- Notification-Haus: in-app = FeedItem (OpportunityOverdueNotification), E-Mail = inline Messaging.SingleEmailMessage (CampaignOverBudgetNotifier/KontingentNotifyJob), KEIN EmailTemplate-Verzeichnis im Repo. E-Mail-Limit-Check vor Versand (Haus 428/537).
- Cron-Slots: 03:00 GroupRollupNightly + 06:00 OpportunityOverdue house-reserviert; 04:00 = SCRUM-550-Vorschlag → 553 nimmt 04:30.
- System.schedule = Org-Step (Laufzeitobjekt), kein Deploy — Haus 550: "deployed aber nie" ohne Org-Step.
- Related-List-Sortierung nicht source-controllable (Haus 432: kein sort-Element) → Org-Step.
- Layouts: nur Classic im Repo; Account-Account Layout ist das gepflegte Account-Layout (hat custom related lists: OpenOpportunityHistory__c.AccountId__c, Realignment_Move__c.Account__c). flexipages/-Verzeichnis = nur Util-Seiten, keine Record-Pages.
- Demo-Device-Layout hat schon Related List Loan_Record__c.Loan_Devic__c (Muster für zweite Related List).
- LoanRecordGuard: beforeInsert bulk-device-query + batch-local openInBatch + addError "already on loan to X" — AC6-Erweiterung hängt dort an; Pickup-Loan-Insert muss NACH dem Reservierungs-Update laufen (Status schon Picked_Up im Buffer → keine Selbst-Blockierung).
- DemoDevicWriteoffGuard-Muster: Marker-PS ohne Rechte, eine PSA-Query pro Save, $User.Id = Running User.
- Formula-Checkbox-Filter-Haus: Overdue_Today__c → ListView SCRUM468_Overdue (gemessen live, 2 Rows) → 553 nutzt Formula Reservation_Upcoming_4W__c für Report-Filter.
- Report: scope org ist source-persistiert; Report-Level-Sharing ("all users") = Org-Step. Report-Typ-Haus: SCRUM483/SCRUM550-Shape (baseObject = Custom-Object).
- Jira-Kommentar kurz halten (lange Bodies werden abgeschnitten, SCRUM-538 gemessen) — Spec steht hier und im Design-Doc.

---

# SCRUM-553 Notizen (Developer) — Baubefunde

## Org / CLI (gemessen)
- Target-Org-Alias: Test-Org. `sf` auth ok (deploy-Vorbedingung).
- API-Version Haus-Dateien: Trigger/Class-Metas = 62.0 (LoanRecordGuard.trigger-meta.xml); sfdx-project sourceApiVersion = 67.0 → neue Metas mit 62.0 wie die Nachbarn.
- Report-Typ-Referenz im Report-File trägt __c-Suffix: `<reportType>SCRUM550_Monatsreport_Servicestunden__c</reportType>` bei Dateiname SCRUM550_Monatsreport_Servicestunden.reportType-meta.xml (Haus 550, remote verifiziert) → 553 analog: SCRUM553_Demo_Reservations__c.
- Report-Groupings NICHT in <columns> (Org-Fehler 'You can't include groupings in the selected columns list', Haus-Deploy 0AfWU00000e9dMT0AY) → groupingsDown separat.
- timeFrameFilter bei NEUEM Report explizit setzen (INTERVAL_CUSTOM 2000-01-01..2099-12-31, dateColumn = Start-Datum) — sonst ergänzt die Org DUE_DATE/INTERVAL_CUSTOM und driftet (Memory, Haus 550).
- params co=1 wie Haus 529/537/550 (Drift-Gate-Parität).

## Apex-Befunde (dieses Ticket)
- Apex SOQL: TODAY ohne Klammern ist gültig (KontingentNotifyJob 'Ablaufdatum__c >= TODAY', DiscountApprovalService 'Start_Date__c <= TODAY' — beide live im Repo); AbsenceSyncHandler-Kommentar nennt TODAY() — beide Formen im Repo, Klammer-Version ist die sichere.
- Date-Formatierung dd.mm.yyyy: Substring-Re-Arrange aus String.valueOf(date) — LoanRecordGuard.historyDate() ist das Haus-Original (ISO 'yyyy-MM-dd'; Date hat keine getDay/getMonth/getYear).
- Marker-PS-Check (Team Lead): DemoDevicWriteoffGuard.mayWriteOff()-Form — eine PermissionSet-Query + eine PSA-Query pro Save, $User.Id = Running User via UserInfo.getUserId().
- FLS-Test-Haus (SCRUM468FlsTest): WITH USER_MODE für Queries im runAs; getDescribe() answers for RUNNING user → Assertions INSIDE runAs; isUpdateable() ist die Haus-API (kein isEditable()); User-Mode-DML (refused save) = LETZTE Methode (MIXED_DML, 442); Fixture-User + PSA outside runAs (User kann sich selbst keine PSA geben).
- Each test METHOD needs its own @isTest (sonst Tests Ran: 0, kein Fehler) — Memory.
- Test.startTest/stopTest genau EIN Paar pro Methode (2. Paar → FinalException) — Memory.
- Trigger.new trägt DB-Werte auch bei im Update-sObject fehlenden Feldern → Partial-Vergleich old/new via Trigger.oldMap ok; Status-Übergänge aus oldMap lesen.
- Pickup-Order: Reservierungs-Update (Status Picked_Up) läuft bereits durch das User-DML VOR dem Loan-Insert im afterUpdate → AC6-Query (Filter Status='Reserved') sieht den eigenen Datensatz nicht. Loan-Insert danach, Reservierungs-Link-Update (nur Reservation_Loan__c, FRESH sObject) zuletzt — beforeUpdate-Guard prüft nur Daten-/Status-Änderungen, Loan-Link-only-Update passiert unbemerkt durch.
- batchContext-Flag: package-private Member sind für Testklassen unsichtbar ohne @TestVisible (Memory) → public static Boolean mit Kommentar, Batch setzt/returnt es um sein DML herum.
- LoanRecordGuard.handleAfterInsert schreibt Device Lent_Out + Current_* auf FRESH sObjects (Id + geschriebene Felder nur) — unverändert übernehmen für AC12.

## Validate-Fehlerliste SCRUM-553 (alle gemessen an Test-Org, 23.12.2026)
- `StringBuilder` existiert in Apex NICHT (Java-ism) → `List<String>` + `String.join(parts, '\n\n')`. Compile-Fehler "Invalid type: StringBuilder" + Kaskaden-Fehler auf die Feld-Referenzen.
- `Database.Batchable` verlangt start/execute/finish — finish() ist Pflicht auch wenn leer ("must implement the method: void Database.Batchable<SObject>.finish").
- PermissionSet-`<description>` > 255 Zeichen → Deploy-Fehler (Memory bestätigt, erneut gemessen).
- `end` ist ein reserviertes Apex-Identifier — nicht als Parameternamen verwenden (DemoReservationGuardTest mkRes: "Identifier name is reserved: end").
- @TestSetup-Static-Variablen erreichen die Testmethode NICHT (gemessen: static custId = null in der Methode → "Reservation_Customer__c is blank") → Ids pro Methode neu queryen (Skill running-apex-tests, Gotcha-Tabelle).
- Dynamisches SOQL (QueryLocator-String): `TODAY - n` → "unexpected token: '-'"; quoted Datum `'2026-12-21'` → "must be of type date and should not be enclosed in quotes"; Apex `'str' + Date`-Concat hängt " 00:00:00" an → "unexpected token: '00'". Was funktioniert: `String.valueOf(Date)` als bare yyyy-MM-dd-Literal (Probe 23.12., Loan_Record__c).
- SOQL-Subquery-Richtung: von Loan_Record__c aus gibt es KEINEN Pfad zu Reservierungen — weder flach `Demo_Reservations__r` noch verschachtelt `Loan_Records_History__r.Demo_Reservations__r` ("does not exist") → Zwei-Stufen-Query im execute(): Chunk-Device-Ids sammeln, EIN Query pro Chunk auf Demo_Reservation__c, Join in Memory.
- Loan_Record__c-Feldrealität (Repo-Liste): es gibt NICHT Loan_Colleague_Name__c, Loan_Due_Date__c, Loan_Returned__c. Richtig: Loan_Colleague__c (Lookup), Loan_Due_Datum__c (Fällig), Loan_Return_Datum__c (Rückgabe), Loan_Is_Open__c = Formula ISBLANK(Loan_Return_Datum__c). Demo_Devic__c trägt Current_Customer__c / Current_Loan_Colleague__c / Current_Loan_Due_Date__c / Current_Loan_Overdue_Days__c.
- Validate mit RunSpecifiedTests trifft den Coverage-Gate (75%): die neuen Testklassen müssen im VALIDATE-Manifest stehen, sonst "Test coverage of selected Apex Class is 0%" → manifest/scr553-validate-phase12.xml kombiniert Phase 1+2+5 (Validate only; Deployment bleibt sequenziell über die Phase-Manifeste).
- `sf project deploy validate --test-level RunLocalTests` dauert > 600 s (CLI-Timeout) → für Vorab-Validate RunSpecifiedTests mit gezielten Klassen; RunLocalTests gehört in CI.
- Validate GRÜN am Ende: 0AfWU00000eAk… exit 0, alle 7 Klassen (5 neu + 468×2) laufen, Coverage-Gate erfüllt.
- MIXED_DML im Test (gemessen, Runs QC5Y + Pyzu): fachliche DML AUSSERHALB eines runAs-Blocks nach PSA-Insert wirft "MIXED_DML_OPERATION … original object: PermissionSetAssignment" — auch wenn das Setup-DML (User+PSA) zuerst steht. Haus-Fix (CampaignRollupServiceTest 537/442): GESAMTES fachliche DML unter runAs (Savepoint) —Owner-Pfad unter runAs(RunningUser-Query), Lead-Pfad unter runAs(lead). try/catch-Tests können MIXED_DML als "erwartete Ablehnung" verschlucken (ac3) — grüne Tests da sind kein Beweis.
- sf apex run test ist ASYNCHRON bei --json: Antwort = {result:{testRunId}}; Ergebnisse mit `sf apex get test -i <runId> -o Test-Org -r json -c` abrufen (Positional-Argument gibt es NICHT, -i ist Pflicht). ALREADY_IN_PROCESS: die Org serialisiert Testläufe — wait + retry.
- Org-Steps erledigt 23.12.: SCRUM553_Reservation zugewiesen an devops-agent@cline.test + meerwais.osmani@resourceful-bear-6f1u4j.com (Read-back PSA + fls-check.sh grün: Read+Edit via SCRUM553_Reservation, Read via SCRUM468_Read). System.schedule 'SCRUM-553 DemoReservationWatch' '0 30 4 * * ?' → Job 08eWU00000xxK7JYAU, NextFireTime 2026-12-24 03:30 UTC = 04:30 CET ✓. Demo-Daten: RES-0001/RES-0002 (553 Demo Kunde GmbH, SN-553-DEMO1/2, 4W-Flags true).
- System.abortCronJob nimmt einen STRING (Job-Id), keinen Id — Compile-Fehler "Method does not exist … abortCronJob(Id)" (gemessen).
- Report-Metadata (gemessen 23.12.): Element heißt `<filter>` (SINGULAR) mit `<criteriaItems>`-Struktur (column/columnToColumn/isUnlocked/operator/value + `<language>en_US</language>`) — `<filters>` mit field/operation/value existiert NICHT im Report-Typ ("Element filters invalid at this location"). Checkbox-Filter-Wert = `1` (Haus 483/Chancen), nicht TRUE. Report-`<name>`-Limit = 40 Zeichen ("Value too long for field: Name maximum length is:40") — alter Name SCRUM553_Reservierungen_Naechste_4_Wochen war 42 → umbenannt in SCRUM553_Reservierungen_4Wochen (Datei + Manifest-Member mitziehen).
- System.runAs braucht EINEN User oder eine Version — Inline-SOQL (`runAs([SELECT …])`) ist eine Liste → "runAs requires a single argument of type 'User' or 'Version'"; zuerst in Variable queryen.

## Review-Runde PR #300 (REQUEST_CHANGES, 23.12.2026)
- Befund: FLS-Gate C rot — NoShowTest/OverdueTest fassten neue Felder ohne System.runAs (fls-gate.py `runas_luecke`: Testklasse mit @isTest ohne "System.runAs(" im Code (Kommentare zählen NICHT — ohne_kommentare()) die neue Felderreferenzen enthält).
- Fix (c0fb0ed): gesamtes fachliche DML + Batch unter runAs(Actor). Actor-PS: NoShow = SCRUM553_Reservation + SCRUM468_Read (Guard-Device-Query); Overdue = + SCRUM468_Loan (Loan-Insert braucht Create/Edit — 468_Read ist read-only). Setup-DML (User+PSA) zuerst, dann runAs-Savepoint (MIXED_DML-Messung oben).
- Gate-Check B beachtet: Agent_Field_Access zählt NICHT für Lücke A, aber B zählt ihn mit; REQUIRED_ASSIGNEES = ("Meerwais Osmani", "devops-agent") — Namen, nicht Usernames (orgübergreifend).
- Test-Org nach Fix: Run 707WU00001cQMlV = 41/41 Pass. fls-gate.py --base origin/master --org Test-Org lokal GRÜN.
- Review-Nichtblockierend mitgenommen: Content-Asserts auf Notice-Body (NoShow: 'freigegeben'; Overdue: Reservierungs-Name im Waiter-Body).
- PickupTest bleibt wie reviewed: ein runAs (Stranger-Methode) genügt dem Gate (klassen Ebene); Happy-Path DML läuft als Runner — in Prod-Validate trägt Agent_Field_Access (pro Org zugewiesen, im Repo-Generator alle Felder).

# SCRUM-553 Notizen (Tester) — Test-Runde 23.12.2026

- Eigener Apex-Run (RunSpecifiedTests, 7 Klassen: 5 DemoReservation* + SCRUM468FlsTest + SCRUM468LendDevicesTest): 41/41 Pass, Run 707WU00001cRCGe, 26,5 s (23.12., Runner = devops-agent@cline.test).
- CronTrigger ist in dieser Org NICHT über `sf data query -t` querybar ("sObject type 'CronTrigger' is not supported") — Nachweis des Scheduled Jobs über `AsyncApexJob WHERE JobType='ScheduledApex'`: DemoReservationScheduler = Queued.
- CLI-User devops-agent@cline.test hat Profil System Administrator → `sf data delete record` funktioniert für E2E-Fixtures trotz PS delete=FALSE (Storno bleibt der fachliche Weg; Löschen nur Test-Fixtures).
- FLS-Negativ verifiziert (Code, nicht nur Name): DemoReservationFlsTest.t14_userWithoutSets_cannotReachTheObject — runAs(Outsider ohne PS) + assertEquals(false, Demo_Reservation__c.SObjectType.getDescribe().isAccessible()).
- Demo-IDs (Test-Org): DEV-0122 a08WU00000medNCYAY (RES-0001: 30.12.2026–06.01.2027), DEV-0123 a08WU00000medNDYAY (RES-0002: 12.01.2027–19.01.2027), Account 553 Demo Kunde GmbH 001WU00002QHaBxYAL, Report SCRUM553_Reservierungen_4Wochen 00OWU00000SNizV2AT (scope organization, grouping Device.Name Asc, Filter Upcoming_4W=1).
- E2E-Sortier-Fixtures (AC9): Starts TODAY+43/+33/+53 in genau dieser ANLAGE-Reihenfolge (nicht-monoton) → Created-Date-Rendierung ist nicht monoton, Monotonie-Assertion scheidet "nach Startdatum" gegen "nach Anlage". Alle Starts > TODAY+28 → Report bleibt bei 2 Zeilen. Cleanup: Reservations → Account → Device (Reihenfolge wegen Lookup-Referenzen).
- PSA-Read-back: SCRUM553_Reservation + SCRUM468_Read je 2 Assignees (005WU000017tEKLYA2, 005WU000017tBhRYAU).

## Test-Runde 2, E2E-Diagnose (23.12., Runs 1-3)

- Related-List-Heading auf GERÄTE- und ACCOUNT-Seite: "Demo reservations (N)" — kleingeschriebenes 'r', Haus-Muster wie 468 ("Loan records"). Case-sensitive Prefix-Regex 'Demo Reservation' findet nichts.
- sectionRows-Grenze: Heading-Zeilen enden mit DOPPETPUNKT (`heading "…" [level=2]:`) — Regex `\[level=2\]$` feuert NIE und verschluckt die nächste Sektion (AC10 las Account-History-Zeilen mit: "Date Field User Original Value New Value" + "23.12.2026, 15:22 Created. devops-agent"). Fix: `\[level=2\]:?\s*$`.
- Account-Grid: erste Zeile ist trotzdem die Spalten-Überschrift (raw.slice(1) korrekt); Geräte-Grid ebenso.
- DD.MM.YYYY als STRING monoton-prüfen ist FALSCH (lexikografisch: "25.01" > "04.02", chronologisch umgekehrt) — auf yyyy-mm-dd konvertieren (dateSortable) bevor Monotonie geprüft wird.
- AC11 Report "Total Records": ERSTE Lesung kann transitorisch sein (Run 2: erst 1, dann 2) — Stability-Poll bis zwei aufeinanderfolgende Lesungen 4 s auseinander übereinstimmen (max 6 Versuche), nicht ein einziges Paar.
- D1 (Befund, keine AC): Geräte-Related-List rendert 4 von 5 Layout-Spalten — Reservation_Colleague__c ("Reserving colleague") fehlt. Attribution komplett: Org-Layout == Repo (Retrieve-Diff nur Kommentar-Zeilen), FLS read=true via Agent_Field_Access/SCRUM468_Read/SCRUM553_Reservation (fls-check.sh), Label non-empty → Plattform-Rendering-Lücke → Architect-Entscheidung.
- AC9-Sortierung (MESSUNG, Run 2): Fixture-Device rendert in ANLAGE-Reihenfolge (04.02, 25.01, 14.02 = F1/F2/F3 angelegt als +43/+33/+53) — NICHT nach Startdatum sortiert. Design hatte bereits vorgemerkt: "nicht source-controllable, Org-Step" (Haus 432); Org-Step vom Developer nicht erledigt. → Bug-Ticket.
- `sf project retrieve start` in den Worktree überschreibt die Layout-Datei (Org-Fassung ohne Kommentare) — danach `git checkout -- <pfad>` zur Restore, sonst Dirty-Tree.
- Fixture-Cleanup funktioniert (CLI-User = System Administrator): nach Run 2 enthielt die Org wieder nur RES-0001/RES-0002, 0 TEST-Accounts.
- `sf data query -t` kann CronTrigger NICHT (s. o.) — Scheduled-Job-Nachweis über AsyncApexJob/JobType=ScheduledApex.

## SCRUM-554 Sortier-Fix AC9 (Developer, 23.12.2026)

- BEFUND-KORREKTUR: Layout-Metadata TRAEGT `sortField`/`sortOrder` pro Related List — official Layout-XSD (RelatedListItem-Sequence: `... relatedList, sortField, sortOrder`), Apex-Ref `Metadata.RelatedListItem.sortField/sortOrder`, Salesforce-Metadata-Doku (Layout Type). Haus-Befund 432 ("kein Sort-Element") betraf LISTVIEW-Metadaten (SCRUM-516-notizen Z. 19) — das Design-Doc (Z. 39) hat den Befund auf Layout-Related-Lists extrapoliert; die Prämisse "nicht source-controllabel" war falsch. Der Org-Step entfaellt damit.
- FIX (Commit 7d9f8b0, Branch feature/SCRUM-553-demo-reservation): `Demo_Devic__c-Demo Device Layout` — `<sortField>Reservation_Start_Date__c</sortField>` + `<sortOrder>Asc</sortOrder>` im `Demo_Reservation__c.Reservation_Device__c`-Block. Asc = AC9-Lesart "sortiert nach Startdatum"; die E2E-Spec akzeptiert asc ODER desc monoton (Spec Z. 210-212) plus exakte Fixture-Menge.
- Belege: Validate 0AfWU00000eArf70AC gruen (RunSpecifiedTests DemoReservationFlsTest); Deploy NoTestRun — State **"Changed"** (bestehendes Layout aktualisiert, kein zweites Layout); Readback: Retrieve aus der Org nach `scratch/554-readback` (gitignored; OutputDir MUSS im Projekt liegen — /tmp wird mit OutputDirOutsideProjectError abgelehnt) Z. 88-89: sortField/sortOrder persistiert.
- Account-Related-List (AC10) bewusst NICHT sortiert: AC10 verlangt nur Sichtbarkeit, kein Sort-Kriterium — minimaler Fix, kein Scope-Übergriff.
- UI-Rendierung bleibt Tester-E2E (AC9-Monotonie-Test): Community-Quelle besagt, der konfigurierte Default-Sort re-applied beim ersten Render; GraphQL-UI-API `relatedListByName` liefert `orderedByInfo` (nicht probiert — Query-Form unbestätigt, kein Guessing).
- E2E-Fixtures des Testers (Starts +43/+33/+53 in Anlagereihenfolge) machen die Monotonie-Assertion zum zulassenden Scheidegerull: nach Deploy rendert die Liste start-aufsteigend → Test gruen.


## Retest-Runde AC9 (23.12. 17:30, Head 0b3317c)

- **E2E 4/4 GRUEN (1.4 min)** — AC9-Monotonie besteht: Fixtures in Anlagereihenfolge +43/+33/+53 rendern start-aufsteigend (Layout sortField/sortOrder Asc, Deploy 7d9f8b0). AC1/AC9 Geraete-Record, AC10 (2 Zeilen DEV-0122/DEV-0123), AC11 (Total Records 2 stabil, beide Gruppen) ebenso gruen.
- D1-Diagnse (keine Assertion, Architect-Entscheidung 24966): Zeile = '30.12.2026 06.01.2027 Reserved 553 Demo Kunde GmbH Show Actions' — 4 Spalten, Reservation_Colleague__c rendert weiter nicht. Bleibt dokumentierter Befund.
- Fixtures via afterAll geraeumt: Org enthaelt nur RES-0001/RES-0002.
- **Finales Urteil: 12/12 AC gruen** (Vorrunde 11/12 + AC9 jetzt gruen). SCRUM-553 an DevOps (Deployment); SCRUM-554 mit gruenem Re-Test geschlossen.
