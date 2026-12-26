# SCRUM-566 — Notizen (Architect)

- Design-Doku: `docs/SCRUM-566-design.md`, Branch `feature/SCRUM-566-ersatzteile` (von origin/master @ a27ce8b).
- Describe-first-Messungen (26.12.2026, Test-Org + origin/master):
  - `Einsatz__c` existiert (SCRUM-565): Kunde__c, Techniker__c, Dringlichkeit__c (Dringlich/Normal),
    Status__c (Anfrage/Geplant/In_Einsatz/Abgeschlossen/Abgesagt/Zur_Neuplanung), Start_Zeitpunkt__c,
    Geloest__c. → D1: KEIN neues Minimalobjekt; Delta-Felder `Abschluss_Grund__c`, `Teile_Vollstaendig__c`.
  - `Einsatz_Geraet__c`: Einsatz__c + Geraet__c → `Delivered_Device__c` (Customer__c, Product__c→Product2, Serial_Number__c).
  - `Fabrikant__c` existiert (2 Records, nameField Text, ReadWrite) → als Hersteller-Lookup wiederverwenden.
  - `Product2`: 26 Records, Family alle null → keine Gerätetyp-Taxonomie → `Geraetetypen__c` als Text(255).
  - `Affected_Device__c.Status__c` = Open/Resolved (SCRUM-564-Basis für Rückruf-Warnung, nur lesend).
  - `Account.Wartungsvertrag__c` (Checkbox) existiert → D5-Momentaufnahme ohne neues Account-Feld.
  - Ersatzteil/Lager/Reservierung-Objekte: 0 Treffer (EntityDefinition %Ersatz%/%Bestand%/%Reservierung%/%Lager%, Test-Org) → Neubau.
  - Apex-apiVersion im Repo: 62.0 (`EinsatzHandler.cls-meta.xml`).
- org list: Aliase `Test-Org` (devops-agent@cline.test), `Prod-Org` (devops-agent@cline.de).
- Worktree: `.wt/scr566` (Shared-Checkout liegt auf feature/SCRUM-424 — nicht anfassen).
- Offene Org-Steps (nicht blockierend): Report-Level-Sharing, öffentliche Gruppen-Membership,
  PS-Zuweisung an devops-agent + Meerwais Osmani (Test-Org) bzw. Prod beim Release.

## Developer-Notizen (SCRUM-566)
- Worktree: /home/fino/wt-566 auf feature/SCRUM-566-ersatzteile (Branch vom Architect, Design ea4805f).
- Phase 1 (Objekte+Felder+ValRules+ListView) generiert via Scratch-Skript; Abweichung: Formula-Checkbox
  Ersatzteil__c.Stillbestand__c statt ListView-Filter `Letzte_Bewegung__c < TODAY-365 OR blank`
  (ListView-Meta kann kein ISBLANK/OR-blank) — im Handoff begründet.
- Org: Test-Org = devops-agent@cline.test (Connected). Prod-Org existiert, NICHT anfassen.
- Phase 2 (Apex, Commit 05ffba0): 11 Klassen + 8 Trigger deployed (NoTestRun), Trigger Active per ApexTrigger-SOQL.
- Phase 3 (Commit 9713e75): 6 PS (SCRUM566_Lager/Techniker/Disposition/Service/Serviceleitung/System) + 5 Klassendeploy;
  alle 6 PS an beide Test-Org-User zugewiesen (12 PSA-Zeilen), Read-back: Ersatzteil-Fixture + fls-check.sh.
- Phase 4 (Tests): 5 Testklassen + Fixtures. Compiliert (NoTestRun-Dryrun Succeeded), deployt 0AfWU00000eEw8L0AS.
  - Apex hat KEINE Varargs: mkUser(String, List<String>) statt String... — Compile-Fehler "Invalid type: String...".
  - Umlaute in Methodennamen illegal ("Invalid character in identifier") → Ueber/Waehrend.
  - SOQL-Relationship auf Inventur_Position__c.Inventur__c heißt `Inventur__r` (relationshipName Inventur_Positionen
    ist der Child-Name; Parent-Path = Inventur__r).
  - System.runAs braucht User-Objekt, nicht Id.
  - cls-meta.xml (apiVersion 62.0) JEDER neuen Klasse beilegen — Deploy sonst "File not found".
  - VerbrauchService-Fix (Phase 4): Zahlungspflichtig-Snapshot wird jetzt bei JEDEM Verbrauch persistiert
    (vorher nur bei Fehlbetrag>0) — AK8 verlangt Sichtbarkeit für jedes Teil.
  - PS-Feinschliff uncommitted→deployed: Disposition Einsatz__c allowEdit=true; Lager Abschluss_Grund editable=false;
    Techniker Ersatzteil-Stammdaten editable=false (read-only UI), Letzte_Bewegung/Mindestmeldung editierbar
    (Trigger-Rollup im User-Kontext, Lektion 436/437/505).
- AK10-Reports: NICHT in diesem Branch gebaut (offener Punkt im Design; Report-Level-Sharing ist Org-Step).
  Im Handoff an Architect kennzeichnen.

## Run-2/3/4-Fixes (2026-12-26, Test-Run-Kette bis 707WU00001cwON1)
- VerbrauchService: `Map<Id,Id>` mit Composite-Key `teilId+'-'+userId` war illegal -> `Map<String,Id>`
  (Fehler: "Invalid id: a14...-005..."). MERKMAL: Composite-Keys brauchen Map<String,Id>, nie Map<Id,Id>.
- VerbrauchService.book(): Trigger.new ist im After-Insert READ-ONLY -> "Record is read-only" (FinalException).
  Zahlungspflichtig-Snapshot + Van_Fehlbetrag jetzt als frische Update-sObjects (new Verbrauch__c(Id=v.Id,...)).
- ReservierungsService.allocateNachWarenannahme: frei = Menge - Reserviert__c war FALSCH, weil der Rollup die
  unterdeckten Aktiv-Reservierungen (die Kandidaten!) selbst zaehlt -> frei negativ, nie etwas bedient (ak4).
  Fix: frei = Menge - nur deckungspflichtige Aktiv-Reservierungen (Unterdeckt=false), per Aggregate-Query.
- Inventur-Sharing: SL-User konnte fremde (fix-User-)Inventur nicht updaten: viewAll reicht fuer LESEN nicht fuer
  Editieren. Fix PS SCRUM566_Serviceleitung: Inventur__c modifyAllRecords=true + allowDelete=true
  (Platform-Regel: "Modify All depends on Delete" — Deploy sonst rot). Design-Zeile 249 deckt das ab:
  "View All bzw. Modify All je Rolle".
- ak6 MIXED_DML: Product2-Insert (fuer Delivered_Device.Product__c, 564-Handler-Guard) nach/zwischen PSA-DML.
  Haus-Muster SCRUM-550 adminUser(): `System.runAs(new User(Id = UserInfo.getUserId()))` = eigener Savepoint,
  isoliert den Product2-Seed gegen die PSA-DML der Fixtures.
- Repro-Klassen (Repro566{,B,C,D}) aus Org geloescht per `sf project delete source -o Test-Org -r -m ApexClass:<Name>`
  (ein De-/Delete-Deploy-Pfad ist per Benutzervereins-Regel gesperrt; `sf apex delete` existiert nicht).


## Handoff-Runde 2026-12-26 (Coverage-Gate, AK10-Reports, Tabs)
- CI-Coverage-Gate = apex-gate.sh Stage 1 (check-only validate des Branch-Deltas, 75 % pro Klasse ueber
  `codeCoverageWarnings`). ReservierungHandler stand auf 53 % -> es brauchte DREI Tests, nicht zwei:
  Van-Grenze-Negativ + Delete-Rollup broughten 63 %; der Restblock war pruefeRueckrufWarnung
  (Zeilen 93-141, AK6) -> Test ak6_rueckrufWarnungBeiReservierungFuerGeraetMitOffenemRueckruf -> 98 %.
  Zeilen 20-21 (e==null-Guard) sind im Test nicht erreichbar (Einsatz__c required -> FK garantiert Existenz).
- Van-Grenze-Negativ-Probe: EIGENER Top-Level-runAs-Block (kein nested runAs — Haus-Regel); Einsatz des
  fixtureUser gehoert einem anderen Techniker; Asserts OUTSIDE des try.
- Rueckruf-Test-Fixture: Delivered_Device + Recall + manuelle Affected_Device__c-Zeile (Status Open) als
  geraeteUser (564-QM_Manage-CUD; Einsatz_Geraet ueber 565-Disp-CUD). Recall NICHT freigeben -> keine
  Scope-Generierung -> kein Unique-Triple-Konflikt (AffectedDeviceHandler laedt INSERT nur Unique-Check).
  Product2-Seed im eigenen Savepoint (SCRUM-550-Muster, MIXED_DML).
- Report-Meta-Fallen (gemessen): Gruppierungsfeld DARF NICHT in <columns> stehen ("You can't include
  groupings in the selected columns list"); <description> max 255 Zeichen. AK10 gebaut: 4 Report-Typen
  (Lagerbewegungen, Verbrauch, Lagerwert, Fehlbestand_Einsaetze) + 6 Reports in reports/Service/.
  Wert__c/Einstandspreis-FLS: nur Lager + Serviceleitung + System — Reports respektieren User-FLS.
- Tabs: Ersatzteil__c, Lagerbestand__c, Inventur__c (Shape Rahmenvertrag__c) + tabSettings in allen 6 PS
  (SCRUM565-Pattern). Deployed; PSA-Readback 2026-12-26 erneut: alle 6 PS an beide Test-Org-User
  (12 Zeilen: devops-agent@cline.test + meerwais.osmani).
- Coverage messen: `sf apex run test --code-coverage --result-format human` = belastbare Tabelle pro
  Klasse. Tooling-ApexCodeCoverage ist PRO TESTMETHODE (Aggregation verfaescht), `sf apex get test`-JSON
  enthaelt keine Coverage. `--synchronous` laesst nur EINE Klasse zu.
- Endstand: 33/33 Tests gruen (Suite 566), CI gruen auf f2aa107 (Run 51953378512), alles deployed in
  Test-Org. Notizen-Commit folgt als Docs-Only-Push.

## Tester-Notizen (SCRUM-566, 26.12.2026, Worktree /home/fino/wt-566)
- Apex-Suite selbst gefahren: Run 707WU00001cxbhwYAA = 33/33 Pass (Head 4e807c1); nach meinem
  AK1-Test-Commit (1adf79c): Run 707WU00001cxO5OYAU = 11/11 Pass in SCRUM566BestandTest
  (neuer Test ak1_auslaufTeilMitNachfolger_restbestandBuchbar).
- E2E-Seed in Test-Org (idempotent, Nummer'T566E2E*'): Kunde E566E2E, ALT/NEU/VTEIL/OLD-Teile,
  Device SN-566-E2E-01, 3 Einsätze (1 mit Verbrauch-Kette, 2 Fehlbestand mit Reservierung 9>5),
  6 Lagerbewegungen. Seed-Skript: Scratch 566_seed.apex (nicht committet — Org-Daten).
- Anon-Apex-Fallen heute: Einzel-SOQL 'Objekt x = [SELECT...]' wirft bei 0 Zeilen -> List-Form;
  Re-Run einer idempotenten Seed-Stelle brauchte die FELDER im SELECT (SObjectException
  'retrieved via SOQL without querying the requested field').
- DOM-Messungen (ariaSnapshot, 26.12.):
  * Ersatzteil-Recordseite: Details zeigt NUR Bezeichnung/Owner/Teilenummer —
    Auslauf__c/Nachfolger__c (und alle übrigen Custom-Felder) NICHT im Layout.
    FLS erteilt (fls-check.sh: 'Sichtbar fuer devops-agent') => Layout-Luecke, kein FLS-Problem.
    Related-Tab: 'No related lists to display'.
  * Delivered_Device-Recordseite: Related-Tab hat NUR 'Device customer histories (0)' —
    KEINE Einsätze/Verbrauch-Related-List. Einsatz-Seite (EPR-0012): Related-Tab
    'No related lists to display'. => AK6-Klausel-1-UI-Pfad existiert nicht (Defekt).
  * /lightning/n/<CustomObjectTab> => 'Sorry to interrupt' (LCE standardManager changePage,
    Error-ID 1472711938) — reproduzierbar AUCH auf dem 565-Baseline-Tab Rahmenvertrag__c
    => Org-Verhalten bei Direkt-URL, kein 566-Defekt. Objekt-Home
    /lightning/o/Ersatzteil__c/home rendert ('Ersatzteile'-Heading + Recently-Viewed-Grid).
- Worktree hatte KEIN node_modules -> Symlink auf Shared-Checkout-node_modules
  (package-lock identisch). Smoke 2/2 gruen danach.

### Re-Test-Runde (26.12., Heads 5a0f3b1 -> 16805ca)
- 567-Fix verifiziert: DOM-Messung (alle Custom-Felder im Details-Tab, 'Auslauf True',
  Nachfolger-Link -> a14WU00000cMJ7lYAG) + E2E AK1 gruen.
- 568-Fix verifiziert: E2E AK6 gruen — Device -> Related -> Grid 'Einsatz-Geraete (Geraet) (1)'
  -> Zeilen-Link (EPR-0012) -> Einsatz direkt -> Grid 'Teilverwendungen (1)' -> Zeile
  'E566 Verbrauchs-Teil' Menge 2 -> Detail-Route (Verbrauch-Record-Datum).
- Volle Suite 6/6 gruen (1m15s, Log 20261226-173541) auf Head 16805ca.
- Seed-Nebenwirkung gemerkt: fa auf Abgeschlossen+Grund=False-Geloest geloest hat den
  D13-Folge-Einsatz (Anfrage) erzeugt -> Unterdeckt-Zaehler 4 statt 2. AK3-Test bleibt
  gruen (erwartetes Erst-Datum dynamisch aus SOQL).
- Spec-Lektion: locator('li').filter({hasText:/^Auslauf True/}) matcht die Lightning-
  Listitem-Textstruktur NICHT ('element(s) not found' bei sichtbarem Feld) ->
  ariaSnapshot + Regex /Auslauf\s+True/ statt DOM-Filter.
- Spec-Commits: 5a0f3b1 (AK1-Labels/AK6-Shape gemessen), 16805ca (Auslauf-Assert).



## Developer-Notizen Bugfix-Runde (SCRUM-567/568, 26.12.2026, Worktree /home/fino/wt-566)
- SCRUM-567: Repo hatte KEINE Layouts fuer die 7 neuen Objekte (42 Layouts, keins
  der 566-Objekte). Org renderte auto-generierte Minimal-Layouts. Fix: 8 Layout-Metas
  aus Org-Retrieve gebaut (Naming `<Object__c>-<OrgLabel> Layout` — Verbrauch__c heisst
  im Layout "Teilverwendung", Inventur_Position__c "Inventur-Position"; falsches Naming
  erzeugt ein SECOND, inaktives Layout, Skill SCRUM-460). Alle Custom-Felder im
  Information-Section; abgeleitete Felder (Formeln/Rollups/Snapshots) Readonly.
  Deploy 0AfWU00000eFR8v0AG Succeeded; Retrieve-Readback bestaetigt (Ersatzteil:
  Auslauf__c/Nachfolger__c et al. praesent). Commit 00cd2aa.
- SCRUM-568: Related-Lists IM Layout (Haus-Pattern, Prezedenz Device_Customer_History
  im selben DD-Layout; FlexiPage relatedListContainer rendert automatisch).
  DD: +Einsatz_Geraet__c.Geraet__c (Spalte Einsatz__c). Einsatz: +Verbrauch__c.Einsatz__c
  (Ersatzteil__c, Menge__c, Van_Fehlbetrag__c) und +Einsatz_Geraet__c.Einsatz__c
  (Geraet__c). Gemessen: CreatedDate/CreatedById als relatedList-Spalten UNGUELTIG
  ("Invalid field ... in related list", Prezedenz 564) -> nur Fachfelder.
  Basis fuer DD/Einsatz = ORG-VERSION (retrieve), nicht Repo-Version: die Org-Layouts
  drifteten (Required-Behaviors, CustomLinks-Section) — Repo-Stand war aelter.
  Commit 91a69c3. CI gruen auf 91a69c3 (Run 51967491825).
- OFFENER PUNKT (in Jira 25121 dokumentiert): AK6-E2E-Regex `/heading "(Eins[äa]tze...)"/`
  matcht das Junction-Heading "Einsatz-Geraete" NICHT (nach "Einsa" folgt "tz-", nicht
  "tze"); ausserdem navigiert ein Junction-Zeilenklick auf die JUNCTION-Seite (nicht
  Einsatz) — Test klickt nur einmal. Kein Direct-Lookup Einsatz__c -> Delivered_Device__c
  (verifiziert). Loesung: Tester passt Regex/Navigation an ODER Architect entscheidet
  ueber alternativen UI-Pfad (neues Feld/Rollup = Schema-Aenderung).
- Retrieve-Fallen (gemessen): --output-dir MUSS im Projektroot liegen (nicht /tmp) und
  NICHT punktpraefixiert sein (".scratch567" -> Status Succeeded, aber 0 Dateien).
  Layout-Member-Form: "Layout:<Object__c>-<OrgLayoutName> Layout"; SOQL auf Layout
  kennt nur Name/Id (weder DeveloperName noch SobjectType).

## Developer-Notizen Korrektur-1-Runde (SCRUM-568, 26.12.2026, Canary-Messung)
- Korrektur 1 (Architect 25124) umgesetzt: DD- + Einsatz-Layout auf master-Basis
  rebuilt, NUR relatedLists-Deltas aus 91a69c3. Commit db9316b. Verifiziert:
  `git diff origin/master` = nur die 3 relatedLists-Bloecke, keine Behavior-/
  Section-Aenderung.
- ORG-DRIFT-FUND (canary-gemisst, 4 Datenpunkte, Test-Org): Layout-Metadata-Deploy
  verhaelt sich differenziert nach Feld-Status:
  * relatedLists-Aenderungen: VOLL angewendet (Hinzufuegen + Entfernen + Restore
    alle bestaetigt via Retrieve — Change_Date__c-Canary landete + wurde zurueckgesetzt).
  * Behavior-Aenderung an Feld whose Org-Verhalten Edit/Readonly ist: ANGEWENDET
    (Product__c Edit->Readonly->Edit, beide Richtungen via Retrieve bestaetigt).
  * Behavior-Aenderung an Feld whose Org-Verhalten REQUIRED ist: NICHT angewendet
    (Serial_Number__c/Customer__c/Delivery_Date__c/Kunde__c bleiben Required;
    Required->Readonly-Canary UND master-Basis-Edit-Deploy wirkungslos).
  * Section/Flag-Entfernen (CustomLinks, show*): NICHT angewendet.
  => Die Required-Drift-Felder sind GESPERRT — ein Layout-Re-Deploy kann sie nicht
  downgraden. "Re-Deploy raeumt Drift weg" gilt fuer relatedLists, NICHT fuer
  Behavior/Sections. Root Cause offen (warum Required gesperrt ist — Field-Level?
  Validation Rule? UI-Constraint aus 564/565?) — Architect/User-Klaerung noetig.
- Retrieve ist FRISCH (kein Cache): relatedList-Canary schlug in derselben Retrieve
  durch, in der Behavior-Canary fehlschlug. `changed=true` im Deploy-Report ist KEIN
  Org-Status-Indikator (identische Datei doppelt deployed -> beide changed=true).
- Canary-Artefakte sauber zurueckgesetzt (Product__c=Edit, Change_Date__c restored).
