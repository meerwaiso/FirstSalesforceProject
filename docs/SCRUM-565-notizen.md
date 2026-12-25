# SCRUM-565 Notizen (Architect) — verifizierte Befunde

Alle Werte am 25.12.2026 gegen `origin/master` @ `dcdc09ef6e4f6a368a666e5f699dfcf57be78372`
und gegen die Orgs gemessen (CLI: `sf data query --target-org Test-Org/Prod-Org`).

## Org-Befunde (Test-Org)
- `Absence__c` vorhanden. Felder (FieldDefinition): `Absent_User__c`, `Start__c`, `End__c`, `Deputy__c`.
  **Nicht im Repo** (kein objects/Absence__c-Verzeichnis auf master) — org-only-Metadaten, wie bei
  SCRUM-457. Wir lesen nur darauf → kein Deploy-Dependency, aber keine Repo-Änderung möglich.
- `Feiertag__c` vorhanden: `Datum__c`, `Bezeichnung__c`. Im Repo + Org.
- `Delivered_Device__c` vorhanden in Test-Org (3 Datensätze): `Customer__c`, `Product__c`,
  `Serial_Number__c`, `Delivery_Date__c`. Im Repo (seit SCRUM-468/564).
- **Account: 136 Felder gescannt — KEINE Öffnungszeiten.** Nur Besuch_*-Felder
  (Ankunftshinweis, Anmeldung_Erforderlich, Anmeldung_Ansprechpartner, Schutzausruestung,
  Aenderung_Am/Von) + Wartungsvertrag_*-Felder.
- Keine Objekte mit Label/API %ffnung%, %esuch%, %Techniker%, %Qualifikation%, %insatz% →
  alles für SCRUM-565 ist neu.
- Prüfpunkt PO (Öffnungszeiten verifizieren): **Aufgelöst — Feld existiert nicht, Neubau Teil der Story.**

## Org-Befund (Prod-Org) — ⚠️ Release-Dependency
- `EntityDefinition IN ('Absence__c','Feiertag__c','Delivered_Device__c','Referenzanfrage__c')`
  liefert **3 von 4**: Absence__c ✔, Feiertag__c ✔, Referenzanfrage__c ✔,
  **Delivered_Device__c FEHLT in Prod-Org** (abgefragt 25.12.2026).
- Konsequenz: Alles, was `Delivered_Device__c` referenziert (unser Geraete-Junction-Objekt,
  Apex-Code), im Prod-Drift-Gate/Release rot, wenn das Bundle das Objekt nicht mitbringt.
  → Release-Bundle-Koordination mit @devops-agent (Status SCRUM-564/468-Release ungeklärt).

## House-Patterns (verifiziert auf master)
- Apex-managed Sharing: `ReferenzanfrageService.buildShare/insertShares` —
  `RowCause.Manual`, `Database.insert(shares, false, System.AccessLevel.SYSTEM_MODE)`
  (Zeile 259-275 der cls). Objektiv-Meta `sharingModel=Private` + Beschreibung nennt
  "Apex-managed Shares (Haus 509) und viewAll-PS".
- `System.AccessLevel.SYSTEM_MODE` ist im Repo bewährt (Haus 509 RB-3/4, 505):
  Mechanismus-Schreibpfad unabhängig vom Object-Recht/FLS des agierenden Users.
- Nacht-Batch-Shape: `CaseReminderBatch` (QueryLocator, 200er-Chunks, Idempotenz-Flags,
  `without sharing` umgeht NICHT FLS → Write-PS `SCRUM436_CaseReminderSystem` nötig).
- Notify-Shape: `RealignmentNotify` (MailPayload im aufrufenden Kontext bauen, Versand im
  Queueable, Haus 447; sendEmail ≤10/Transaktion, ≤100 Empfänger je Mail; Chunking).
- PS-`objectPermissions` mit `viewAllRecords`/`modifyAllRecords` sind Haus-praxis
  (z. B. SCRUM417, SCRUM442, Agent_Field_Access).
- PS-Naming: `SCRUMnnn_Feature`. Trigger-Shape: `<Thema>Trigger` + `<Thema>Handler`
  (AbsenceSyncTrigger/AbsenceSyncHandler, AccountVisitInfoTrigger/Handler).
- Layouts: nur Classic `.layout-meta.xml` im Repo; Lightning/FlexiPage = Org-Step.
- Listenansichten: nicht retrievable, kein Sort-Element in der Quelle (Messung 432)
  → sortierte Listen als Report (Sortierung in der Quelle persistence-fähig, Messung 477).

## CLI-/Tooling-Messungen
- FieldDefinition queriedt nur mit reified-Spaltenfilter: `WHERE EntityDefinition.QualifiedApiName = 'X'`
  funktioniert; CROSS-OBJEKT `WHERE Label LIKE ...` ohne EntityDefinitionId →
  "a filter on a reified column is required". `OR`/Disjunctionen → "Disjunctions not supported".
- `sf data query --output-file` braucht `--result-format json`; JSON-Struktur: `records` auf
  oberster Ebene (nicht `result.records`).
- Test-Org hat 3 Delivered_Device__c-Datensätze (zu wenig für echte Vorschlags-Rankings —
  Tester braucht Fixtures).

## Developer-Befunde (25.12.2026, gemessen gegen Test-Org + Deploy-Validator)
- **Deploy-Gate erzwingt Feld-Shape** (pre-flight vor Deploy, meldet alle Fehler auf einmal):
  - Checkbox-Felder brauchen `<defaultValue>false</defaultValue>` — ABER: Formel-Checkbox
    darf KEIN defaultValue haben ("Can not specify a defaultValue for CustomFields that have
    a formula").
  - `<type>Formula</type>` existiert NICHT: type = Rückgabetyp (Number/Checkbox/Text...),
    Plus `<formula>` + `<formulaTreatBlanksAs>`. `<formulaType>` ist ungültig.
  - Required-Lookup-Felder brauchen `<deleteConstraint>Restrict</deleteConstraint>`
    ("must specify either cascade delete or restrict delete").
  - **User-Lookup:** weder Restrict noch required möglich — Haus-Shape (gemessen an
    Handed_Over_From__c, Wiedervorlage_Von__c): `required=false`, kein deleteConstraint.
    Pflicht-Through-X geht nur über Apex.
  - Formelpicker: Picklist-Feld nur via `ISPICKVAL(Feld, "Wert")` in Formeln, nie `Feld = "Wert"`.
- **Formelfelder in fieldPermissions sind OK** (Haus-Präzedenz SCRUM382 Customer_Since_Days__c,
  SCRUM529 Data_Quality_Anzeige__c) — der Agent_Field_Access-Fehler "no CustomField named ...
  SLA_Eingehalten__c found" war nur Folgefeld des fehlgeschlagenen Feld-Deploys.
- **Klassen ohne `.cls-meta.xml` werden aus dem Deploy-Paket still excluded** (Manifest
  listet sie, Deploy zeigt nur Trigger). Symptom: "Variable does not exist: <Klasse>" in
  Trigger-Compile. Fix: cls-meta.xml je Klasse (apiVersion 62.0, status Active).
- `sf project deploy validate` akzeptiert KEIN `--test-level NoTestRun` (nur Deploy-Start);
  für Metadata-Validierung `RunRelevantTests` (läuft 0 Tests, validiert in Sekunden).
- Deploy-Phasen (eigene Manifeste): phase1 Objekte/Felder/VR + Agent_Field_Access,
  phase2 PS + Layouts, phase3 Apex (RunSpecifiedTests, 3 Testklassen), phase4 Reports/LWC.
- Apex-API-Messung Test-Org (nicht verfügbar): `System.convertTimezone(String,String,DateTime)`,
  `Date.dayOfWeek()`, `Datetime.dayOfWeek()`, `Datetime.nowGmt()`, `Time.valueOf(String)`,
  `Time.format(String)`. Wochentag via Epoch-Arithmetik (`RecallDeadlineService.isWorkingDay`
  identisch). Lokale Zeit via `DateTime.format()`/`Date.valueOf(format)` + `Time.newInstance(h,m,s,ms)`.
- Zweiter Trigger auf `Absence__c` (EinsatzAbsenceTrigger) statt Erweiterung des
  SCRUM-457-Mirrors (AbsenceSyncTrigger) — Mirror bleibt unangetastet.

## Developer-Befunde Teil 2 (25.12.2026, Testläufe + Org-Messungen)
- **GEMESSEN (Probe G7, deployeter Debug-Trigger):** `Trigger.new.IsClosed` ist im
  **before-update**-Trigger noch `false`, auch wenn `Status='Closed'` gesetzt wurde —
  die Plattform leitet IsClosed erst nach den before-Triggern ab. Ein Guard, der
  `old.IsClosed==false && new.IsClosed==true` prüft, feuert NIE. Fix: Closed-Erkennung
  über `CaseStatus` (`SELECT ApiName FROM CaseStatus WHERE IsClosed = true`, einmalig
  gecached; CaseStatus hat ApiName+IsClosed, KEIN Value/Category-Feld).
- **GEMESSEN (Proben R1–R5, Wegwerf-Testklasse):** Nach einem `PermissionSetAssignment`-Insert
  (Setup-DML) darf in derselben Test-Methode **kein** Non-Setup-DML mehr außerhalb von
  `System.runAs` stehen — auch nicht in späteren runAs-Blöcken (`MIXED_DML_OPERATION`,
  "original object: PermissionSetAssignment"). User-Insert allein ist unproblematisch.
  Haus-Muster: Setup-DML (User+PSA) zuerst im Systemkontext, GESAMTES Business-DML in
  einem runAs-Block (SCRUM410/418/428/457/488/536).
- **GEMESSEN (Probe G8):** `TRANSFER_REQUIRES_READ` beim Owner-Default
  (`OwnerId = Techniker__c`) → der Ziel-User braucht im Test die PS mit Read auf
  `Einsatz__c`; ohne Grant schlägt der Insert fehl.
- **GEMESSEN (Probe G8, OWD Private):** Bei Owner=Techniker kann ein Disponent mit nur
  `viewAllRecords=true` + `modifyAllRecords=false` KEINEN fremden Einsatz ändern
  (`INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY`). AC "Disponenten dürfen alle Einsätze
  ändern" erzwingt `modifyAllRecords=true` — die Plattform verlangt dafür
  `allowDelete=true` ("Modify All depends on Delete"). Design-Zeile 217 ("kein Delete")
  ist damit technisch nicht haltbar; Absage-statt-Löschen bleibt als Prozessregel.
  **Abweichung im Ticket dokumentiert, vom User delegiert entschieden.**
- **GEMESSEN:** `TriggerDescription` ist in dieser Org weder per SOQL noch per
  `Schema.TriggerDescription` accessible; Tooling-Objekt heißt `ApexTrigger`
  (`sf data query --use-tooling-api -q "SELECT Name, Status FROM ApexTrigger ..."`).
- **Wegwerf-Klassen** (`SCRUM565GateFDebugTest`, `SCRUM565MixedDmlProbeTest`) aus dem Repo
  entfernt; Löschen aus der Org per destructiveChanges ist per Agent-Deny-Regel gesperrt →
  als harmlose Pass-Stubs (`stub_noop`) in der Org belassen, **manuelle Bereinigung nötig**.
- **Testlauf 25.12.:** 24/24 grün (SCRUM565PlanungGateTest 14, VorschlagTest, CaseGuardTest).
  Alle 6 PS zugewiesen an devops-agent + Meerwais Osmani (Read-back: 12 PSA-Zeilen).
  SLA-Scheduler registriert: Job `08eWU00000y9xTCYAY`, CRON `0 30 1 * * ?`.
- **Phase-4-Manifest** (Reports/LWC/CRT) im Repo, noch NICHT validiert/deployt —
  Report-Risiko: `dateGranularity=Month` ohne Repo-Präzedenz (21× `Day`).

## Developer-Befunde Teil 3 (25.12., Review-Runde)
- **Phase 4 deployt** (Reports/LWC/ReportType/FlexiPages, 8 Komponenten, 0 Fehler):
  - `Einsatz_Planung_RecordPage` (RecordPage, Template `flexipage:recordHomeTemplateDesktop`, Region `main`)
  - `Meine_Einsaetze_AppPage` (AppPage, Template **`flexipage:defaultAppHomeTemplate`**, Region `main` —
    `appHomeTemplateDesktop` existiert NICHT, Validator-Fehler)
  - ReportType-Cross-Objekt-Felder muessen im ReportType als Spalte deklariert sein
    (`Kunde__c.Name`, `Fall__c.CaseNumber`, `Techniker__c.Name` — Haus-Prezedenz SCRUM561),
    sonst `Invalid field name: Einsatz__c$Kunde__c.Name` im Report.
  - Report-`description` max 255 Zeichen (CI-Hartfehler).
  - LWC-Template: `{idx, number}` ungueltig (LWC1196 Komma-Operator) — `{idx}` geht.
- **CI-Rot-Falle:** Apex-Gate-Stufe 2 "in sync" — Testklassen muessen VOR dem CI-Lauf
  in der Test-Org deployed sein, sonst "Test-Org holds a different version".
- **Coverage-Gate:** >=75% je geaenderter Klasse; VorschlagTest +3, CaseGuardTest +5 Tests.
- **GEMESSEN:** `Database.Stateful`-Batch serialisiert Zaehler zwischen Chunk-Transaktionen —
  `Database.executeBatch` im Test sieht die Zaehler NICHT; start/execute/finish direkt aufrufen.
- **GEMESSEN:** `applyPlanungGates` respektiert `suppressPlanungGuards` jetzt auch beim Insert.
- **GEMESSEN:** `Test.getQueueableJobs()` existiert in dieser Apex-Version NICHT (Compile-Fehler) —
  Idempotenz ueber Zweitlauf-Assert statt Job-Count.
- **Delete-Guard** (Review 25097a): `EinsatzTrigger before delete` -> `EinsatzHandler.beforeDelete`;
  nur Status Abgesagt loeschbar. Historie ist Master-Detail — Kinder vor Eltern loeschen.
- **CI GRUEN** auf Head `18f6210` (Run 51825032550); Tests 32/32 in Test-Org.
- Ticket: "Inueberpruefung", Assignee architect-agent (Kommentar 25099).

## Developer-Befunde Teil 4 — O-1 Placement (25.12.2026, Branch feature/SCRUM-565-lightning-placement)

### Befunde
- Setup-/App-Builder-Seiten (FlexiPageList, Page-Detail, viewPageAssignments) rendern unter
  Automation NICHT: 26 Probes, 5 Browser-Konfigurationen (Chromium headless, headed Xvfb,
  System-Chrome-Kanal, UA-/webdriver-Override, 1920x1080): "CSS Error"-Dialog + dauerhaftes
  "Loading..."; textContent 13886 vs. innerText 1559 (Inhalt da, unsichtbar). Aura-Seiten
  (Object Manager, App Manager) rendern. => Manueller Setup-UI-Weg fuer Agenten nicht
  durchfuehrbar; Metadaten-Route ist der einzige automatisierbare Weg.
- CLI/Metadata/Tooling: kein Page-Assignment-Typ (Registry), `sf lightning` = nur dev,
  Tooling API keine FlexiPage-Aktivierung (SCRUM-411-Befund). Offizielle Doku: Aktivierung =
  App-Builder-UI ODER View-Action-Override => deploybar ueber actionOverrides.
- House-Pattern (508 e819e15 / 509 0bf2013 / 564-Notizen; DOM-verifiziert via 564-E2E 25.12.):
  actionOverride im Objekt-Meta = Aktivierung:
  View / content=Einsatz_Planung_RecordPage / formFactor=Large / skipRecordTypeSelect=false /
  type=Flexipage. Deploy 0AfWU00000eDqPx0AK Succeeded; DOM-Readback: Karte
  "Techniker-Vorschlaege" rendert auf /lightning/r/Einsatz__c/a10WU0000Sps8ZcYQI/view.
- Nebeneffekt bare Page (564-Notizen dokumentiert, "keine Related Lists/Feed"): Standard-
  felder/Related-Lists verschwinden => 565-E2E "Record-Page-Felder"
  (Status/Geplant/SLA-Endtermin) wuerfe rot + Design Z317 ("Abschluss editing ueber die
  Standard-Record-Seite") verletzt.
  => FlexiPage auf rich page gehoben (Shape Packt Account_Record_Page, adaptiert):
  header=force:highlightsPanel; maintabs=flexipage:tab (Detail active=true, dann
  Related-Lists); detailTabContent=force:detailPanel; relatedTabContent=force:relatedListContainer;
  main=einsatzVorschlag + flexipage:tabset. Validator-Befund: flexiPageRegions nutzen
  `itemInstances` (NICHT `componentInstances` — letzteres wird abgelehnt).
- Tab-Weg (Technikersicht): CustomTab `Meine_Einsaetze` (lwcComponent=meineEinsaetze, Haus-Shape
  508 Commission_Finance_Overview) + Target lightning__Tab + tabSettings Visible in
  SCRUM565_Einsatz_Techniker. URL-Format (507-Spec gemessen): `/lightning/n/<DevName>` —
  `/lightning/t/` leitet auf Home um (auch hier gemessen). DOM-Readback:
  `c-meine-einsaetze` rendert auf /lightning/n/Meine_Einsaetze ("Meine Technikerbesuche").
- CLI-Retrieve ist in diesem Worktree unzuverlaessig ("Nothing retrieved" fuer existierende
  Komponenten — Tooling-Query beweist Gegenteil: CustomTab Id 01rWU00001dwG8gYAE).
  Verifikation via Tooling-API/DOM, nicht via Retrieve.
- Rich-Page-Validierung zweischrittig fehlgeschlagen -> Fixes:
  (a) "mode REPLACE, Parent-Region existiert nicht" -> `<parentFlexiPage>flexipage__default_rec_L</parentFlexiPage>`
  (Plattform-Default-Parent, EquipmentCalibration-Praezedenz);
  (b) "componentInstance doesn't have an identifier" -> eindeutiger `<identifier>` je
  componentInstance (API v53+-Anforderung). Validate 0AfWU00000eDqmX0AS gruen (12/12),
  Deploy Succeeded (c369bb0).
- DOM-Readback FINAL (45 s): /lightning/r/Einsatz__c/a10WU0000Sps8ZcYQI/view -> len 1566,
  hatStatus/hatSLA/hatGeplant/hatVorschlag ALLE true. Highlights-Panel ("Technikerbesuch
  EPR-0000" + Aktions-Buttons), Vorschlags-Karte und Detail-Felder (Status/Geplant/
  SLA-Endtermin) gerendert — E2E-Assertionen erfuellt. Tab /lightning/n/Meine_Einsaetze:
  `c-meine-einsaetze` rendert (Bestand, 507-URL-Format).
- E2E-Spec-Headerkommentar ("rendert CURRENT Classic-Layout ... NICHT aktiv platziert",
  Befund T-565-1) ist damit veraltet; Feld-Test sollte unveraendert gruen laufen (Tester-Domain).
