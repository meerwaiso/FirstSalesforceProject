# SCRUM-555 Notizen (Tester) — gehärtete Befunde, überleben Kompression

Ticket-Stand beim Übernehmen: Assignee tester-agent, Spalte Testen ✓ (Read-back 23.12.).
PR #301, Head c6916d0, CI-Smoke grün auf genau diesem Head (Architect-Review Run 51442832219).

## Auftrag (Architect-Handoff)
- E2E-Spec `tests/e2e/SCRUM-555-referenzanfrage.spec.ts` (im Design benannt) = Tester-Arbeit.
- Report-Verifikation via UI (AC11).
- Genannter Nicht-Blocker: Report 1 hat KEINEN Quartals-Filter auf Gespraech_Datum__c
  (Design-Abweichung) — Entscheidung PO/Developer: relativer Filter als Fast-Follow
  oder All-Zeit-Sicht. Testbar ist der Report trotzdem.

## AC-Liste (11, aus Ticket-Beschreibung) + benannte Apex-Artefakte (GitHub-Review 301)
- AC1 Markierung+Default heute+12M: ac1_erstmarkierungSetztGueltigBis365 + fls_setPS_ansprechpartnerSichtbarUndEditierbar
- AC2 abgelaufen blockiert+Erneuerung: g2_abgelaufeneZustimmung_blockt + erneuerungBatch_mailEinmaligUndResetBeiErneuerung
- AC3 Widerruf sofort: g3_widerruf_blocktSofort + accountTrigger_widerrufUndErneuerungOwner
- AC4 Liste gleiche Branche zuerst: controller_verfuegbareReferenzenGleicheBrancheZuerst
- AC5 Owner entscheidet, Ablehnung+Begründung, Rep informiert: decide_nurKontoinhaberMitBegruendungspflicht + decide_ablehnungMitBegruendungMailEnthaeltSie
- AC6 3 Werktage TL: eskalationBatch_3WerktageMappingUndEinmaligkeit + eskalationBatch_ohneMappingHinweisAnRequester + workingDaysSince_moFrOhneFeiertage
- AC7 Quartalslimit 2: g4_quartalslimit2_blockt + g4_schluesselMismatch_zaehltNull + protokoll_zaehlerWritebackUndLazyReset
- AC8 Beschwerdesperre+Warnung: g5_offenerHighCase_blockt + g5_geschlossenerHighCase_laesstDurch + controller_requestReferenceUndContactGate
- AC9 Gesprächsprotokoll: protokoll_zaehlerWritebackUndLazyReset + protokoll_guardsFremderUndOhneZusage
- AC10 letzte Nutzung am Kunden: Protokoll-Writeback + Layout in allen 4 Account-Layouts
- AC11 Quartalsauswertung: Report 1 (Quartal) + Report 2 (Nie angefragt, AccountList) — UI-Verifikation TESTER
- FLS/Sharing-Negativ: fls_ohnePS / fls_readPS_discoverySichtbarPIINicht / sharing_zweiterRepSiehtFremdeAnfrageNicht / systemfeld_userEditBlocktTrotzFLS

## Org-Fakten aus Developer-/Architect-Notizen (gemessen 23.12., noch zu verifizieren)
- Objekt Referenzanfrage__c (Private), 12 Felder; Account 13 Felder; Referenzanfrage__Share existiert.
- 4 PS zugewiesen an devops-agent@cline.test + meerwais.osmani@... = 8 PSA-Zeilen (Read-back Developer).
- Scheduler: Eskalation CRON 0 10 4 * * ? (04:10), Erneuerung 0 20 4 * * ? (04:20), WAITING (CronTrigger per plain data query querybar — Haus-521).
- relationshipName Org-Defaults: Account__r / Opportunity__r / Decision_By__r.
- LWC-Platzierung auf Opportunity-Lightning-Seite = Org-Setup-Schritt 2 (App Builder) — Developer-Notizen erwähnen ihn NICHT → prüfen!
- Reports deployed (Phase 5), Repo trägt Org-Version (dateGranularity Day ergänzt).

## House-Patterns für die Spec (aus Repo gelesen)
- Seed: idempotente anonyme Apex `sf apex run --file tests/e2e/scr555-e2e-seed.apex`, fixer Name TEST-555-*, Sweep alter Records; Readback-Zeile SCR555-E2E-SEEDED.
- Spec-Helpers: tests/e2e/record-page.ts — openRecordPage(page, path), openDetailsTab, openRecordDetails, expectFieldVisible(page, label), startInlineEdit(page, fieldLabel), saveInlineEdit(page).
- Preflight: requireData([...]) aus tests/e2e/preflight.ts in test.beforeAll (ein SOQL je AC, alle L gaps auf einmal).
- Report-Spec-Muster (SCRUM-428): /lightning/r/Report/<Id>/view, Frame url enthält lightningReportApp, table tbody tr, Live-SOQL-Ground-Truth statt hartcodierter Zahlen.
- Run: scripts/e2e-run.sh tests/e2e/<spec> --all (whole spec = einziger Verdict); Smoke zuerst: npm run test:e2e:smoke.
- Report an Jira: HTML aus test-report/index.html aus dem SHARED Checkout anhängen (Allowlist = Shared Checkout, Worktree-Pfad wird abgelehnt).

## Befunde

### Runde 1 (23.12., Tester) — ERGEBNIS: RÜCKGABE an Developer-Agent, zwei Defekte

**D1 — LWC-Panel nicht platziert (blockiert AC4 + Panel-Pfade von AC5/AC8):**
- Pfad 1: FlexiPage-SOQL (Tooling): 15 Seiten, KEINE Opportunity-Record-Seite.
- Pfad 2 (UI-Probe 22:44): /lightning/r/Opportunity/<Probe-Opp>/view rendert Standard-Seite;
  Marker 'Referenzkunden'/'Verfügbare Referenzen'/'Anfragen'/'Kontaktdaten' = 0 im body.innerText.
- Org-Setup-Schritt 2 des Designs (App Builder) wurde nicht ausgeführt und nicht read-back-gegeben
  (Developer-Notizen Phasen 1–6 nennen ihn nicht; Architect-Handoff nennt ihn nicht als erledigt).

**D2 — Referenzanfrage__c ohne Layout: Entscheidung + Protokoll per UI unerreichbar:**
- Layout-SOQL (Tooling): nur 4 Opportunity-Layouts, KEIN Referenzanfrage__c-Layout.
- UI-Probe Record-Page (RAQ-0000, a0kWU00000Yrrx3YAB): Details zeigt nur Standardfelder
  (Anfrage-Nr., Owner, Account, Opportunity, Created/Modified By) — Status__c,
  Entscheidung_Begruendung__c, Gespraech_* fehlen (Marker-Scan über gesamten Text: 0 Treffer).
- List Views rendern: 'Offene Referenzanfragen' 1 Zeile, Spalten Anfrage-Nr./Account/Opportunity/Status;
  'Meine Referenzanfragen' hat KEINE NAME-Spalte (Zeilenfilter per RAQ-Nummer schlägt fehl).
  Inline-Edit nicht conclusively geprüft — für das Urteil irrelevant: AC9 braucht
  Gespraech_Datum/Ergebnis/Notiz, die in KEINER ListView als Spalte stehen und auf der
  Record-Page (D2) ebenfalls nicht existieren.
- Design-Ursache: Design spezifiziert Layouts nur für Account (Komponente #9);
  ein Layout/FlexiPage für Referenzanfrage__c wurde nicht designet -> Architect-Konsultation
  beim Fix empfohlen (Tester überstimmt keine Architektur-Entscheidung).

### Verifiziert OK in Runde 1
- Smoke 2/2 grün (29.5 s) — Session-Layer intakt, auth/storage-state.json im Worktree erzeugt.
- AC1-Trigger-Default gemessen (anon Seed): Erstmarkierung ohne Gültig-bis -> heute+365
  (2027-12-23) ✓; expliziter Wert (+30 Tage) wird übernommen ✓.
- PSA-Read-back eigene Messung: 4 PS × 2 User (devops-agent, Meerwais Osmani) = 8 Zeilen ✓.
- Reports existieren (Folder Sales): SCRUM555_Referenznutzung_Quartal = 00OWU00000SNrmg2AD,
  SCRUM555_Nie_angefragte_Referenzkunden = 00OWU00000SNrmf2AD. AC11-UI-Verifikation steht aus
  (kommt in Runde 2 nach dem Fix).
- Probe-Fixtures gesweept: 0 Accounts/0 Requests mit TEST-555-PROBE; Scratch-Skripte entfernt.
- AC2/AC3/AC6/AC7/AC8/AC10 + FLS/Sharing-Negativ: benannte Apex-Artefakte im GitHub-Review gemappt
  (33/33 apex-gate beim Developer) — Tester-Re-Run folgt in Runde 2, Ticket liegt bis dahin beim Developer.

### Repo-/Org-Fakten (gemessen Runde 1)
- Opportunity-Seed per anon Apex: Name+AccountId+StageName+CloseDate reicht; Account-Insert mit
  Ist_Referenzkunde__c=true setzt den +365-Default auch im Anon-Kontext (Insert-Zweig der Guards).
- Referenzanfrage__c hat Auto-Nummer (RAQ-0000ff); Share-Zeilen nach Insert wirft der Trigger.
- Worktree ohne node_modules -> Symlink auf Shared-Checkout-node_modules funktioniert (Smoke/Probe grün).
- Probe-Rezept (bei Fix erneut auszuführen): FlexiPage-SOQL + UI-Probe Opportunity-Page (Marker)
  + Layout-SOQL Referenzanfrage__c + Record-Page-Marker-Scan.

### Handoff Runde 1 (23.12., 22:47 Uhr)
- Bug-Ticket: **SCRUM-556** (Bug, developer-agent) — D1+D2, verlinkt auf SCRUM-555 ('Relates to').
- SCRUM-555: zurück auf 'In Bearbeitung' (Implementierung), developer-agent, Kommentar 24981.
- Runde 2 (nach Fix, Ticket liegt dann wieder in Testen bei mir):
  1. Fix-Read-back prüfen (FlexiPage Opportunity + Layout Referenzanfrage__c) — eigener Probe-Check.
  2. E2E-Spec tests/e2e/SCRUM-555-referenzanfrage.spec.ts schreiben (Design: AC-Fluss Panel →
     Anfrage → Entscheidung → Protokoll; Seed scr555-e2e-seed.apex nach Probe-Seed-Muster,
     Prefix-Sweep gegen Zähler-Akkumulation über Läufe — Systemfelder sind per Trigger
     user-seitlich NICHT resetbar (Guard), frische Accounts pro Lauf oder Counter-aware assertions).
  3. Report-UI-Verifikation AC11 (beide Report-IDs oben; Muster SCRUM-428: Frame lightningReportApp,
     Live-SOQL-Ground-Truth) + Quartals-Filter-Entscheidung klären (Architect-Review Punkt 1:
     Fast-Follow relativer Filter vs. PO bestätigt All-Zeit-Sicht).
  4. Apex-Re-Run ReferenzanfrageTest + SCRUM555FlsTest (scoped) für Coverage-Tabelle Observed-Spalte.
  5. Coverage-Tabelle (11 Zeilen, Observed = Artifact-Output) + HTML-Report an Jira (aus Shared
     Checkout test-report/ anhängen).

### Runde 2 (Teil, 23.12. 23:05–23:20) — D2 verifiziert; AC11-Reports: 1 Konflikt + 1 Defekt
- D2 OK (SCRUM-556 Kommentar 24986): Request-Record-Page 8/8 Marker + Edit-Affordances;
  Account 10/10 inkl. Werte (AC10 UI bestätigt). Mechanik live über Trigger-Pfad:
  Zugesagt stempelt Decision_By/Date; Abgelehnt+Begründung akzeptiert; Protokoll →
  Zaehler=1, Schluessel 2026-Q4, Letzte_Nutzung=heute+Opp-ID.
- Report 1 (00OWU00000SNrmg2AD): rendert OK (Total 1 stabil t0/t4, Gruppe Alpha(1),
  alle Spalten, Zeile = Testgespräch 23.12.). ABER: hartgecodeter GESPERRTER Quartalsfilter
  (Gespraech_Datum >= THIS_QUARTER < NEXT_QUARTER, isUnlocked=false) — existierte in c6916d0
  (Datei: 2 Treffer) und im Dateikopf dokumentiert → Review-Punkt-1-Premisse ("trägt den
  Filter NICHT") falsch; Konflikt mit PO 24985 (All-Zeit-Default). Fast-Follow muss UMKEHREN
  (Filter entfernen). Konsolidierung: Developer/Architect (Kommentar 24987).
- Report 2 (00OWU00000SNrmf2AD) DEFEKT: Total 0, SOQL-Ground-Truth 1 (Delta-Fixture).
  Org-Retrieve = Branch-Datei identisch (nur Kommentar-Header). Verdacht: Checkbox-Filterwert
  '1' statt Haus-Präzedenz 'True' (alle 4 Haus-Checkbox-Filter nutzen True: SCRUM467 x2,
  SCRUM520, Marketing_Konsent — Dateikopf dieser Datei zitiert die Präzedenz selbst).
  Zweitverdacht: Spalten-Token 'Account.<feld>' im AccountList-Typ ohne Repo-Prezedenz.
  → Bug SCRUM-557 (verlinkt, developer-agent, In Bearbeitung).
- D1 weiterhin OFFEN: FlexiPage 23:15 = 15 Seiten, keine Opportunity-Seite — Klick steht aus.
- Fixtures TEST-555-R2-2026-12-23-231022-* bleiben bis Runde-2-Abschluss in der Org
  (Repro SCRUM-557: Delta; Report1-Zeile: RAQ-0001-Gespräch). Danach Prefix-Sweep.
- R2-IDs: Alpha 001WU00002QIfo2YAD, Beta 001WU00002QIfo3YAD, Delta 001WU00002QIfo4YAD,
  Gamma 001WU00002QIfo5YAD, Opp 006WU00000VwfTyYAJ, RAQ-0001 a0kWU00000YrshpYAB
  (Zugesagt+Gespräch Positiv), RAQ-0002 a0kWU00000YrshqYAB (Abgelehnt+Begründung).
- Probe-Skripte (uncommitted, tests/e2e/scratch/): scr555-r2-seed.apex,
  scr555-r2-protokoll.apex, probe555-r2.js (+out/out2.txt) — Blueprint für E2E-Seed/Spec;
  beim Runde-2-Abschluss löschen oder kommitieren.
### Runde 2 (Fortsetzung, 24.12. 00:00–00:35) — D1 verifiziert; Reports verifiziert; NEUER DEFECT SCRUM-558; Routing an Developer

- **D1 DOM-Probe** (Skript tests/e2e/scratch/probe555-r3.js, Output probe555-r3-out.txt,
  Screenshot probe555-r3-opp.png — alle untracked in tests/e2e/scratch/, Blueprint für Runde 3):
  Opportunity 006WU00000VwfTyYAJ (TEST-555-R2-...-Opp, Account Gamma 001WU00002QIfo5YAD, Electronics):
  Panel 'referenzKundenPanel' gerendert — 6/6 Marker (ariaSnapshot UND body-Text), 3 Zeilen:
  Alpha (gleiche Branche, Electronics, Telefon), Delta (gleiche Branche, Electronics, Nur_Nennung),
  Beta (ohne Badge, Consulting, Besuch) — AC4-Ordnung OK (gleiche Branche zuerst, andere sichtbar).
  **SCRUM-556 geschlossen** (Erledigt, Transition 41, je Architect-Routing 24995).
- **NEUER DEFECT — SCRUM-558** (Bug, developer-agent, In Bearbeitung, verlinkt auf 555):
  Spalte 'Zustimmung bis' rendert 'Invalid Date' in ALLEN 3 Zeilen.
  Root Cause gemessen: ReferenzAnfrageController.getAvailableReferences (~Z. 92):
  `row.gueltigBis = a.Zustimmung_Gueltig_Bis__c.format()` -> Locale-String (de: '23.12.2027');
  referenzKundenPanel.js:38: `new Date(r.gueltigBis)` parst das nicht -> 'Invalid Date'.
  Ground Truth SOQL (00:05): Alpha 2027-12-23, Beta 2027-01-22, Delta 2027-02-21 — alle gueltig.
  Gegenprobe: Report 2 rendert dasselbe Datum korrekt ('21.02.2027') — Fehler panelspezifisch.
  Nebenbefund (Mayotte im Bug): 'Referenzart' rendert Roh-Wert 'Nur_Nennung' statt Label
  'Nur namentliche Nennung' (Report rendert Label) — Developer-/PO-Entscheidung.
- **Report-UI AC11 (SCRUM-557 verifiziert, geschlossen)**: Report 2 (00OWU00000SNrmf2AD)
  Total 1 stabil t0/t4, Viewer-Hint 'Last Activity' WEG, Zeile = Delta
  (Electronics / Nur namentliche Nennung / 21.02.2027 / devops-agent) = Ground Truth COUNT 1.
  Report 1 (00OWU00000SNrmg2AD) Total 1 (Alpha / Zugesagt / 23.12.2026 / Positiv).
- **SCRUM521-Notizen-Widerspruch** (Architect-Frage aus 24992): 521-notizen Zeile 42 (10.12.):
  '83 Felder, alle 5 Gruppen-Felder MISSING'; Architect (23.12., v62.0): 136 Spalten inkl. Custom.
  Eigener REST-Re-Describe (analytics/reportTypes/AccountList v62.0): HTTP 401 — nicht conclusively.
  Lehre-Zeile in 555-notizen braucht Versions-/Datums-Vorbehalt; Re-Describe vom Developer
  mit funktionierendem Analytics-Zugriff offen.
- **Fixture-Sweep TEST-555-R2-***: DIFFERIERT/verschoben — die Fixtures sind jetzt Repro-Daten
  für SCRUM-558. Sweep am Runde-3-Abschluss (E2E-Seed swept den Prefix ohnehin).
- **Routing**: SCRUM-555 -> 'In Bearbeitung' (Transition 2), developer-agent (Kommentar 24997).
  Runde-3-Items: E2E-Spec tests/e2e/SCRUM-555-referenzanfrage.spec.ts, Apex-Scoped-Re-Run
  (ReferenzanfrageTest, SCRUM555FlsTest), Coverage-Tabelle (11 Zeilen) + HTML-Report, Sweep.

### Runde 3 (24.12. 08:30-09:00) — 558/559 verifiziert, Suite 8/8, Apex 33/33, Sweep, Routing an DevOps

- **558 verifiziert** (DOM-Probe 08:40, probe555-panel-rows.js auf altem R2-Opp):
  'Invalid Date' WEG — 3 Zeilen mit Daten (12/23/2027, 2/21/2027, 1/22/2027; Test-Browser
  en-US: toLocaleDateString() folgt Browser-Locale, de-User bekommen DD.MM.YYYY).
  Nebenbefund mitgefixed: Picklist-Labels ('Telefonat', 'Vor-Ort-Besuch',
  'Nur namentliche Nennung' statt Rohwerte). Spec-AC4 hat jetzt D3-Pin (071470f,
  locale-tolerant: kein 'Invalid Date' + Datums-Regex).
- **559 verifiziert**: Spec AC5 beide Flows asserten 'Anfrage RAQ-<Nummer> wurde gestellt'
  (verschaerft nach Developer-Fix b0eb35a) — gruen; Apex-Pin (message enthaelt RAQ-)
  im eigenen 33/33-Lauf.
- **Suite-Laeufe**: Lauf 1 (071470f): 6/8 — AC11 Report 1 rot beim Gruppierungs-Header
  (RENDER-RACE: Header rendert erst nach Total-Poll; Gegenmessung: Re-Probe 7 s spaeter
  = Header da, Report inhaltlich korrekt). Fix c6e53f2 (Header-Assert mit Retry nach
  stableTotal). Lauf 2: **8/8 gruen (2.8 min)**, Head c6e53f2, afterAll rest-e2e=0.
- **Apex-Scoped-Re-Run (Eigenmessung)**: RunSpecifiedTests ReferenzanfrageTest +
  SCRUM555FlsTest -> Run 707WU00001cXlkd: **33 ran, 100% Pass, 0 Fail, 0 Skip** (48.4 s).
- **R2-Fixture-Sweep** (manuell, Runde-3-Ende, scr555-r3-sweep.apex, Kinder zuerst):
  SCR555-R3-SWEEPED rest-accounts=0 rest-opps=0; SOQL Re-Messung TEST-555% = 0 Accounts.
- **Routing**: 558 + 559 geschlossen (Erledigt, 41). SCRUM-555 -> Deployment (4),
  devops-agent (PR #301, Head c6e53f2; CI laeuft kein Playwright — E2E-Urteil = dieser Lauf,
  CI-Gates Metadata/Apex/Lint/Drift sind DevOps' Merge-Gate).
- Offener Nicht-Blocker: SCRUM521-Lehre-Zeile (24999) — Versions-Vorbehalt oder
  Developer-Re-Describe mit funktionierendem Analytics-Zugriff.

### Runde 3 vorbereitet (24.12.) — E2E-Spec geschrieben + Startplan
- **E2E-Spec** tests/e2e/SCRUM-555-referenzanfrage.spec.ts (8 Tests serial): AC4-Liste
  (Gleich-Branche-zuerst + G2/G4/G5/unmarkiert NICHT in Liste), AC1-Markierung (Default
  heute+365 per SOQL-Readback ISO->DD.MM.YYYY), AC5-Zusage (Panel-Anfrage -> Decision_By/
  Date-Stempel per SOQL -> Kontaktdaten-Button freigeschaltet), AC5-Ablehnung (Guard ohne
  Begruendung: SOQL-Status bleibt Offen; mit Begruendung durchgesetzt + Panel-Text
  'Begründung: ...'), AC9-Protokoll (Writeback Letzte_Nutzung + Zaehler per SOQL), AC3-
  Widerruf (Theta raus aus Panel-Liste), AC11-Report1/Report2 (Stable-Total vs. Live-
  SOQL-Ground-Truth; Report-1-Name bleibt je 24993 — NICHT als Bug werten).
- Seed tests/e2e/scr555-e2e-seed.apex: Prefix TEST-555-E2E-<stamp> (sweepet Alte vorab),
  quarterKey via public ReferenzanfrageService.quarterKey; Clean scr555-e2e-clean.apex
  sweepet NUR E2E-Prefix — R2-Fixtures bleiben 558-Repro bis Story-Ende (separater
  manueller Sweep).
- Spec-Haertungen (Selbstreview vor Commit): Dummy-Assertion entfernt; Datums-Assertions
  gegen SOQL-Readback statt Lokal-Datum (Org-TZ-Falle: 00:40 CET = Vortag UTC);
  Decision-Stempel per SOQL statt User-Name-Text; Label-Strings verifiziert (R2-Probe
  10/10 + field-meta: 'Zustimmung gueltig bis', 'Referenzart', 'Status', 'Gespraech*'-
  Labels; Picklist-Optionen Telefonat/Zugesagt/Abgelehnt/Positiv).
- Runde-3-Reihenfolge (nach 558-Fix, Head > eec8e34): (1) smoke -> Spec-Lauf, (2) 558-Fix-
  Verifikation + 'Zustimmung bis'-Spalten-Assert NACHSCHÄRFEN (Spec umskipt die Datums-
  spalte bewusst, bis der Fix da ist), (3) Apex-Scoped-Re-Run ReferenzanfrageTest +
  SCRUM555FlsTest (Observed-Spalte; NICHT waehrend Developer-Gate-Laeufen — Test-Budget),
  (4) Coverage-Tabelle (11 Zeilen) + HTML-Report (test-report/index.html aus SHARED
  Checkout an Jira), (5) R2-Fixture-Sweep (Prefix TEST-555-R2, Kinder zuerst), (6)
  Sign-off: Kommentar + 'Deployment' + devops-agent + Ping (4 Aktionen).

### Prä-Verifikation (24.12., Pre-Fix-Head eec8e34+Tests) — Zwischenstand
- Lauf 1 (00:37): Spec-Bug (openRecordDetails haengte im Details-Tab-Klick am
  30s-Default — Guidance-Dialog SCRUM-515 deckt Buttons ab). Fix 91432be:
  openPanel ohne Tab-Wechsel (R3-Probe: Panel rendert im Default-View),
  openDetails-Helfer raeumt Dialog vor JEDEM Klick ab, 120s-Budget.
- Lauf 2 (00:40): Kollektion 0 Tests — beforeEach brauchte Destrukturierung. Fix
  b393409 (({}, testInfo)).
- Lauf 3 (00:43): **AC4 GRUEN** (Liste: Order + G2/G4/G5/unmarkiert), **AC1 GRUEN**
  (Markierung, Default heute+365 per SOQL-Readback, Referenzart + Ansprechpartner,
  Persistenz nach Reload), **AC5-ROT**: Erfolgsmeldung lautet 'Anfrage null wurde
  gestellt' — Root Cause gemessen: createRequest gibt r nach Insert zurueck, r.Name
  ist im Speicher-Objekt null (Plattform; Re-Query = RAQ-0004, Auto-Number ok).
  → **Bug SCRUM-559** (Low, developer-agent, verlinkt auf 555). Spec-Meldungsassert
  entkoppelt (/wurde gestellt/), damit Runde 3 nicht an 559 rot wird.
- Nachschärf-Liste Runde 3 ergaenzt: (2a) 558-Fix → 'Zustimmung bis'-Spalten-Assert
  auf echtes Datum; (2b) 559-Fix → Meldungs-Assert auf /RAQ-\d+ wurde gestellt/.
- Fixtures: Seed sweepet TEST-555-E2E-Prefix (Lauf 3 afterAll: rest=0), R2-Repro
  (TEST-555-R2-*) bleibt bis Story-Ende stehen.
- Lauf 4 (00:53): 4/8 GRUEN (AC4, AC1, AC5-Zusage, AC5-Ablehnung inkl. Guard +
  Panel-Text). AC9-ROT: Spec-Bug — der erste Edit-Klick versetzt die GANZE
  Sektion in den Edit-Modus (record-page.ts:84), danach gibt es keine
  'Edit <Field>'-Buttons mehr; zweiter startInlineEdit lief ins Leere.
  Fix d824c51: Datum/Notiz direkt als Inputs im Edit-Modus.
- Lauf 5 (00:57): **7/8 GRUEN** — AC9+AC10 (Protokoll -> Zähler=1, Schluessel,
  Letzte-Nutzung-Writeback UI+SOQL), AC3 (Widerruf -> sofort raus aus Liste),
  AC11-Report 1 (Name bleibt + All-Zeit-Description + Ground-Truth-Total +
  Gruppierung). AC11-Report 2 ROT NUR wegen meiner Zusatz-Assertion
  'Last Activity fehlt': der Text tauchte im Frame-Text auf, aber der
  Failure-Screenshot zeigt ihn visuell NICHT, und zwei Proben (00:05 r3 +
  01:03 probe555-lastactivity.js, jeweils mit Fixtures) fanden 0 Treffer in
  innerText UND innerHTML — nicht reproduzierbar, kein AC-Inhalt (557-Regression
  faengt der Ground-Truth-Total-Assert: CRT-Defekt -> 0 Zeilen -> rot).
  Assertion entfernt; Report 2 laeuft dann ueber Name + Total + Spalten.
- Lehrstelle: Zusatz-Assertions aus Proben-Momentaufnahmen ('Hint war weg')
  buendeln ein nicht-deterministisches UI Artefakt mit — AC-nahe Assertions
  (Total/Spalten/Name) sind die haltbare.
- Lauf 6 (01:06, Head 0d64b5e): **8/8 GRUEN** (3m38s) — Prae-Verifikation
  COMPLETE auf Pre-Fix-Head. Alle 8 UI-Fluesse belegen: AC4 (Liste/Order/
  Guards), AC1 (Markierung/Default/Persistenz), AC5 (Anfrage->Zusage->
  Kontaktdaten), AC5b (Ablehnungs-Guard + Begruendung + Panel-Text), AC9+AC10
  (Protokoll->Writeback), AC3 (Widerruf->sofort raus), AC11 R1+R2 (Ground-
  Truth-Totals/Spalten/Name). Runde 3 = Re-Run auf FIXIEM Head + 2 Assert-
  Verschärfungen (558 Datums-Spalte, 559 RAQ-Nummer) + Apex-Scoped-Re-Run +
  Coverage-Tabelle + HTML-Report + R2-Sweep + Sign-off. Spec-Commits 91432be/
  b393409/d824c51/0d64b5e sind lauter tests/-Delta — Approval traegt (DevOps-
  Delta-Regel).