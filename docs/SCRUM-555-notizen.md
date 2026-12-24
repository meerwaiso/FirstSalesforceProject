# SCRUM-555 Notizen (Architect) — gehärtete Befunde, überleben Kompression

Repo-Survey-Basis: origin/master @ ea35171 (fetch 2026-12-23). Org: Test-Org via sf-CLI.

## Org-Fakten (gemessen 2026-12-23)
- Case-Picklists: Type=Mechanical/Electrical/Electronic/Structural/Other (KEIN Beschwerde-Typ);
  Priority=High/Medium/Low; Status=New/Working/Escalated/Closed; Origin=Phone/Email/Web.
- Kundenstatus__c=Standard/Premium; Servicebereich__c=Technik/Vertrag/Rechnung/Allgemein.
- User: 11 Stück, UserRole.Name bei ALLEN null (Rollen-Hierarchie ungenutzt — wie 445/509).
- User.ManagerId: nur 4/11 belegt.
- Account.Industry befüllt (10 Accounts: Electronics, Consulting, Transportation,
  Construction, Energy×3, Apparel×2, Hospitality, Biotechnology, Education).
- Organization-SOQL hat KEINE Sharing-Model-Spalten (AccountSharingModel etc. existieren
  nicht — „No such column"; OWD nicht per SOQL lesbar, wie Memory sagt).
- Es gibt bereits: Case.Offene_High_Cases_Kunde__c (Number, systemgepflegt, SCRUM-420,
  Prädikat: Status≠Closed + Priority=High) — maintained by CaseEscalationKunde.cls.
- DiscountApprovalManager__c existiert: Rep__c(User), Manager__c(User), Region__c,
  Rotation_Seq__c; Pflege-PS SCRUM445_DirectManager_Map.

## Repo-Fakten (Haus-Patterns)
- Freigabe-Flow-Haus: Discount_Request__c + DiscountApprovalEscalationBatch/Scheduler
  (SCRUM-445/509); workingDaysSince (Mo–Fr, DiscountApprovalService:429);
  Notify: FeedItem-Queueable (509) bzw. Messaging.SingleEmailMessage inline (550, kein
  Template-Verzeichnis im Repo).
- Quartals-Key-Pattern: RepQuarterlyTargetKeyTrigger → CommissionConfigKeyHandler
  (Unique_Key Text, weil formula+unique abgelehnt wird — gemessen 2026-12-05).
- Report-Typen: Custom-Object → reportTypes/SCRUMnnn_*.reportType-meta.xml
  (baseObject + sections/columns/<table>; Shape SCRUM483/550). Account-Report →
  reportType AccountList („Account" ist KEIN gültiger Wert — Haus-Kommentar im Repo).
  Report-Feldpfade: Objekt$feld.Pfad (550: Monatsabschluss__c$Account__c.Name);
  groupingsDown FLAT; scope organization.
- Share-Objekt-Suffix: <Object>__Share (509-Notiz; „Discount_Request__Share falsch" —
  vor erster Share-DML describe-verifizieren). Share-Inserts: 509 RB-3 grün
  (allOrNone=false, SYSTEM_MODE), Probe-Pflicht in allen Schreibpfaden (Haus 505:
  DML im FLS-Modus des agierenden Users).
- sharingModel-Enum im Repo nur Private/ReadWrite/ControlledByParent (PublicReadOnly
  abgelehnt — 509-Notiz).
- Account-Layouts: 4 Stück im Repo; 471-Präzedenz: neues Account-Feld in ALLEN vier.
  Delta-Regel 468/469: Branch-Datei = master + nur dieses Ticket.
- apiVersion 67.0 (DiscountApprovalService.cls-meta.xml).
- LWC-Haus: discountApprovalPanel (Approval), CustomerTransferController-Pattern
  (public without sharing + statische @AuraEnabled).
- PS-Namensraum: SCRUMnnn_<Thema>[_Read|_Set|_System|_Teamleitung|_Write].
- fls-gate.py: jedes neue Feld braucht fieldPermissions-Eintrag (required/MD exempt —
  required-Felder: Plattform lehnt fieldPermissions ab, Haus 505a).
- Apex-Gate: scripts/apex-gate.sh --base origin/master --tests <cls> (scoped green ≠ Gate).
- CronTrigger in Test-Org querybar per PLAIN `sf data query` (ohne -t) — KORREKTUR
  2026-12-23 (Architect Kommentar 24980, selbst gemessen); Tooling(-t)/REST-Pfade
  lehnen es ab (Haus-504/521-Differenz). Evidenz: State=WAITING-Read-back.
- Feiertag__c existiert (Objekt) und wird genutzt von KontingentRecalcJob/
  CaseReminderService/DiscountApprovalService — 509 hat trotzdem Mo–Fr ohne
  Feiertagstabelle gewählt (O-3 dort).

## Entscheidungen (Kurzfassung, Details im Design-Dokument)
- Objekt: Referenzanfrage__c (Private OWD).
- Dringend = Priority High + IsClosed false (ADR-4).
- TL = DiscountApprovalManager__c-Mapping, Fallback ManagerId, dann Requester-Mail (ADR-3).
- Account-OWD unverändert; Liste über without-sharing-Controller (ADR-5).
- PII: Ansprechpartner nur im Set-PS + Controller-Gate (ADR-6, Residuum O-2).
- Zähler = erfasste Gespräche (AC-wörtlich) + G6 Pending-Duplikat-Guard (ADR-7).
- Batches: Eskalation 04:00, Erneuerung 04:30 (Kollisionsprüfung O-3).

---

# SCRUM-555 Notizen (Developer) — ab hier Developer-Abschnitt, überlebt Kompression

## O-3 Kollisionsprüfung Scheduler (erledigt 2026-12-23)
- Org hat 12 Scheduled Jobs (AsyncApexJob JobType='ScheduledApex', alle Queued; CronTrigger per plain data query querybar — 2026-12-23 korrigiert, Haus-521).
- 04:00 bereits durch andere Tickets vorgeschlagen: AccountSatisfactionScheduler, KontingentNotifyScheduler, OpportunityRiskScheduler; 04:30: DemoReservationScheduler.
- ENTSCHEIDUNG: Eskalation CRON `0 10 4 * * ?` (04:10), Erneuerung `0 20 4 * * ?` (04:20) — frei, nah am Design-Willen. CRON ist Laufzeit (System.schedule in Test-Org), KEINE Metadata.

## Entscheidungen/Abweichungen Developer
- E2E-Spec = Tester-Arbeit (Haus-Regel: Playwright-Testartefakte beim Tester); Developer liefert ReferenzanfrageTest + SCRUM555FlsTest im selben PR.
- Share-Insert-Pfade proben: after-insert (Owner) und Escalation-Batch (TL), beide Database.insert(shares, false); SYSTEM_MODE fuer Service-Schreibpfade wie Haus 509 RB.
- workingDaysSince/isWeekend: Kopie aus DiscountApprovalService.cls:432ff (Mo–Fr, Zeller) nach ReferenzanfrageService (ADR-9: Copy statt Cross-Ticket-Import, Quelle benannt).
- Deploy-Reihenfolge: Phase 1 Felder+Objekt (NoTestRun-Dryrun, dann Deploy NoTestRun) → Phase 2 Apex → Phase 3 PS → Phase 4 Layouts → Phase 5 Reports (Tokens vorher Analytics-API) → Tests separat via sf apex run test (Haus-Memory: Test asserting new PS metadata fails in deploy WITH tests).

## Read-back-Evidenz Test-Org (fortlaufend)
- Phase 1 (Feld+Objekt): deployed; FieldDefinition-Readback: Referenzanfrage__c=11 Felder, Account=13 Felder, Referenzanfrage__Share existiert (EntityDefinition).
- Phase 2 (Apex+LWC): deployed; ApexClass LIKE 'Referenz%' = 8, ApexTrigger AccountReferenzTrigger+ReferenzanfrageTrigger = Active.
- Phase 3 (PS): 4 PS deployed; zugewiesen an devops-agent@cline.test + meerwais.osmani@resourceful-bear-6f1u4j.com; PermissionSetAssignment-Readback = 8/8 Zeilen.
- Phase 4 (Layouts): 4 Account-Layouts deployed (Section "Referenzkunde", 13 Felder).
- Phase 5 (Reports): ReportType + 2 Reports deployed; Retrieve zurueck ins Repo (Haus ADR-7: Org-Version carried, Org hat dateGranularity Day ergaenzt).
- Phase 6 (Tests): ReferenzanfrageTest + SCRUM555FlsTest deployed (NoTestRun); Testlauf via sf apex run test (Ergebnis s.u.).

## BEFUNDE (kompiliert/deployt gemessen 2026-12-23, API 67.0)
- relationshipName in CustomField-Metadata wird beim Deploy IGNORIERT: Org-Hauptung per Describe = Default (Feldname+__r) → Account__r/Opportunity__r/Decision_By__r. SOQL-Pfade muessen diese Namen nutzen.
- Test.setCurrentDate(Date) UND Test.setCurrentDateTime(Datetime) existieren in API 67 NICHT (Compiler + anon-Probe). Haus-Weg: Test.setCreatedDate(Id, Datetime) (SCRUM509DiscountApprovalTest Z.713).
- Case.IsClosed ist in DML nicht schreibbar (systemverwaltet) — Status='Closed' genuegt.
- Apex-SOQL: COUNT() ohne Alias/Spaltenname bricht den Parser (COUNT() c → "Unexpected token"); Haus-form: COUNT(Id) caseCount.
- Apex hat KEINEN List-Comparator: Comparable nicht parametrisierbar (API 67), List.sort() nur natuerlich → Insertion-Sort im Controller.
- Anonyme Klassen (new X(){...}) sehen KEINE lokalen Variablen der umgebenden Methode (keine Closures) → Flag-Aufrufe direkt statt Runnable-Wrapper.
- PS-Description ≤ 255 Zeichen (Deploy lehnt laenger ab); modifyAllRecords=true erfordert allowDelete=true.
- ListView-Spalten auf Custom-Object: bare API-Namen (Objekt.faeld wird doppelt_gelöst: "Referenzanfrage__c.Referenzanfrage__c..."); Standard-Spalte = NAME-Token (CreatedDate als Spalte abgelehnt).
- TextArea nimmt KEIN <length> in Metadata (Design-Wunsch 320 nicht umsetzbar → Default-TextArea).
- Required-Lookup braucht <deleteConstraint>Restrict|Cascade</deleteConstraint>.
- Layout-Manifest-Members = DATEINAMEN-Form mit %28 (%28Sales%29), nicht "(Sales)".
- sf project retrieve: Flag ist --output-dir (nicht --outputdir) und muss INS Projekt zeigen.
- sf org assign permset: -b/--on-behalf-of fuer Usernames (nicht -u); -n nimmt mehrere PS, -b mehrere User.
- sf apex run: Code kommt per -f &lt;datei&gt;, kein Inline-Flag.
- Standard-Profil (Test-Org) hat 0 FieldPermissions-Zeilen → Negativ-FLS-Tests ohne PS erfuellbar (gemessen 2026-12-23).
- Deploy-Reihenfolge hat funktioniert: Felder → Apex → PS → Layouts → Reports → Tests (je NoTestRun-Dryrun vorher, je separater Commit).

## FINAL-EVIDENZ (2026-12-23, Handoff-bereit)
- **apex-gate GREEN** (validate + in-sync + run): `scripts/apex-gate.sh --base origin/master --tests ReferenzanfrageTest,SCRUM555FlsTest` — 33/33 Tests, Outcome Passed.
- **Coverage** (sf apex run test --code-coverage): ReferenzAnfrageController 88%, ReferenzanfrageHandler 97%, ReferenzanfrageService 99%, ReferenzanfrageNotify/Batches/Scheduler/Trigger 95-100% — alle >= 85%.
- **fls-check.sh Account Referenzart__c**: URTEIL "Sichtbar fuer devops-agent@cline.test"; Zuweisung 4 PS x 2 Benutzer (devops-agent@cline.test, meerwais.osmani@resourceful-bear-6f1u4j.com) = 8 PermissionSetAssignment-Zeilen.
- **Scheduler**: System.schedule ohne Exception ausgefuehrt fuer "SCRUM-555 Referenz-Eskalation (04:10)" (CRON 0 10 4 * * ?) und "SCRUM-555 Referenz-Erneuerung (04:20)" (0 20 4 * * ?). READ-BACK nachtraeglich erbracht (2026-12-23, plain `sf data query`): beide CronTrigger State=WAITING — 08eWU00000xz7R2YAI (0 10 4 * * ?), 08eWU00000xz7R3YAI (0 20 4 * * ?), StartTime 2026-12-23T21:17:33Z. KORREKTUR eines frueheren Befunds: 'nicht querybar' galt nur Tooling(-t)/REST/anon-Apex-Pfaden; plain data query funktioniert (Haus-521, ArchitectKommentar 24980). Vor-Schedule-Messung: 0 sichtbare Jobs (keine Kollision).
- **relationshipName FINAL**: Element im Metadata PFLICHT (Validate: "Must specify: relationshipName"), WERT wird vom Deploy IGNORIERT — Haus-Messung: Handover_Acct_From -> Org Handed_Over_From__r; Cases_Drittparty_Fabrikant -> Org Drittparty_Fabrikant__r; Phase 1: Referenzanfragen -> Org Account__r. Org-Pfade = Default (Account__r/Opportunity__r/Decision_By__r). ACHTUNG Release: Prod-Verhalten bei Erst-Anlage nicht messbar (nie deployt) — Drift-Gate/release-deploy.py ist das Netz; falls Prod den Wert anwendet, sind die zwei Controller-SOQL-Pfade anzupassen.
- **Controller-Messbefunde** (Probe555Share/ProbeWS, inzwischen geloescht): (1) Apex-SOQL ENFORCELT FLS im User-Kontext — "No such column" fuer Felder ohne FLS-Read (widerspricht Design-ADR-6-Aussage "Apex-SOQL erzwingt keine FLS" — Architect-Korrekturnoetig). (2) without-sharing-SOQL liefert "List has no rows" fuer User OHNE Record-Zugriff (OWD Private, keine Share) — getContactData faengt QueryException jetzt polite ab (Existenz wird nicht geleakt).
- **Weitere API-67-Befunde**: Test.setCurrentDate/setCurrentDateTime existieren NICHT — Haus-Weg ist Test.setCreatedDate(Id, Datetime) (SCRUM509DiscountApprovalTest Z.713). Case.IsClosed nicht schreibbar (systemverwaltet); geschlossener Case verlangt Customer_Satisfaction__c (ValRule SCRUM-442). User-Alias max 8 Zeichen. MIXED_DML: Setup- und Non-Setup-DML nicht in EINER Testmethoden-Transaktion (Reihenfolge egal — Probe-Messung). Nach Request-Insert existieren 2 Share-Zeilen: Manual (Handler) + Owner/All (Plattform-Automatik fuer den Requester).
- **Design-Abweichung (dokumentiert im Handler)**: Share an Kontoinhaber = Edit statt Read — ohne Edit-Share kann der Owner nicht per UI entscheiden.
- **Probe-Klassen** (Probe555Share/ProbeWS/ProbeWSShared) nach gruener Messung aus Repo UND Org entfernt (Haus-Regel). Probe547* gehort SCRUM-547 — unangetastet.

## Runde 2 — Bug SCRUM-556 (2026-12-23, Tester-Rueckgabe D1+D2)

### D2 — Layout Referenzanfrage__c: GEFIXT und deployed
- File: `layouts/Referenzanfrage__c-Referenzanfrage Layout.layout-meta.xml` (Haus-Naming
  <Obj>__c-<Label> Layout; Label = "Referenzanfrage"). Shape: Discount_Request__c-Layout (3 Sections,
  TwoColumnsTopToBottom, 5 trailing Flags).
- Behaviors: Status__c, Entscheidung_Begruendung__c, Gespraech_* = **Edit** (Entscheidungs- und
  Protokoll-Pfad per Record-Page); Name/Account__c/Opportunity__c/Decision_By__c/Decision_Date__c/
  Eskaliert_Am__c = Readonly. Trigger stempelt Decision_By__c/Decision_Date__c bei Status-Aenderung
  (Handler Z.140-141) — direkter Status-Edit ist der designed Pfad, Guards (Begründungspflicht)
  laufen trigger-seitig unabhaengig der Quelle.
- UI-Zugaenge: Requester = OwnerId des Datensatzes (Default bei Insert → automatischer Full-Zugriff);
  Kontoinhaber = Edit-Share (Handler Z.55, dokumentierte Design-Abweichung). Beide Pfade funktionsfaehig.
- Read-back: Deploy Succeeded; **Org-Version retrieved und committed** (Haus-Regel 468: Org-Diff =
  customLabel-Normalisierung, Required-Behavior auf Name/Account__c, trailing CustomLinks-Section).
- **BEFUND — Layout-Tooling-SOQL ist ein False-Negative-Kanal**: `SELECT Name FROM Layout WHERE
  TableEnumOrId='Referenzanfrage__c'` liefert 0 Zeilen AUCH NACHdem das Layout existiert und per
  Retrieve zurueckkommmt (Name in vollstaendiger Abfrage sichtbar: "Referenzanfrage Layout").
  Regel: Layout-Existenz NUR per Retrieve pruefen, nie per Layout-SOQL. (Die D2-SOQL-Evidenz des
  Testers war ein False Negative — D2 selbst war real, UI-Probe ergaebt es.)

### D1 — LWC-Platzierung Opportunity: GEMESSEN, Eskalation an Architect (Entscheidung offener Punkt)
- Haus-Mechanismus (508/509, Prod-proven): actionOverrides in object-meta.xml
  (actionName=View, content=<FlexiPage>, formFactor=Large, type=Flexipage) macht die Seite zum
  Org-Default — fuer CUSTOM objects. Standard-Object = im Haus ohne Precedent (15 FlexiPages in
  der Org: 8 Utility Bars, Tab-Seiten, 2 Custom-Object-RecordPages).
- Messung 2026-12-23 (Dry-Runs, null Org-Impact): (a) FlexiPage-Haus-Shape fuer Opportunity
  validiert (Description-Cap 255 getroffen und korrigiert); (b) Override-Fehler "does not exist or
  is not a valid override" war eine KASCADE der ungultigen Seite — mit gultiger Seite akzeptiert die
  Plattform den View-Override auf Opportunity (Dry-Run Succeeded); (c) echter Deploy von
  CustomObject:Opportunity kaskadiert auf **81 Feld-Komponenten** (Repo/Org-Drift-Risiko);
  (d) minimal_page (Panel only) als Org-Default = Regression der Standard-Seite (Felder/Related
  Lists/Feed weg) — nicht regressionsfrei testbar; (e) CLI-Verifikation der Aktivierung nicht
  möglich: record-ui (layoutTypes=Full) zeigt das LAYOUT-Modell, nicht die FlexiPage (Haus 509:
  Aktivierungs-Beweis = Tester-DOM-Probe).
- Vorbereitete Artefakte: `scratch/d1-prepared/` (FlexiPage + Opportunity.object-meta.xml mit
  actionOverrides-Block) — Worktree-scratch wird nach 24h.gepruned; Re-Anlage ~2 Min aus diesen
  Specs. Nicht committed (Branch = deployter Stand).
- Optionen fuer Architect: (1) UI-Schritt App Builder (design-konform; Template erhaelt
  Standard-Komponenten → regressionsfrei; Precedent 546 = User-Klick; Prod-Release dann manueller
  DevOps-Schritt, Drift-Gate-Luecke); (2) Deploy-Route 508 (drift-gate-sicher, Prod-reproduzierbar;
  aber 81-Komponenten-Kaskade + regressionsbehaftete minimal Page + DOM-Verifikation durch Tester);
  (3) Hybrid: Deploy-Route mit reicher Page (Standard-Komponenten-Namen vorab per Doku clawson).
  Developer-Empfehlung: Option 1 fuer Test-Org-Runde-2-Geschwindigkeit; Option 3 falls Architect
  Drift-Gate-Paritaet fuer Prod verlangt.
- Quartals-Filter-Frage (Architect an Developer/PO): Developer-Votum = **Fast-Follow** — Report ist
  fuer AC11 testbar wie er steht; Scoping-Entscheidung (relativer Quartalsfilter vs. All-Zeit-Sicht)
  gehoert zur PO zusammen mit O-5 (Zaehler-Semantik).

## Runde 2b — SCRUM-557 (Report-2-Fix) + Report-1 nach PO 24985 (2026-12-23)

### SCRUM-557: Root Cause war der Report-TYP, nicht der Filterwert
- **Gemessen (Analytics-Describe AccountList, 2026-12-23): der Standard-Typ exposelt
  nur 7 feste Spalten** (DUE_DATE, USERS.NAME, ACCOUNT.NAME, ADDRESS1_STATE, TYPE,
  RATING, LAST_UPDATE) — Ist_Referenzkunde__c / Noch_nicht_angefragt__c fehlen.
  Filter auf nicht-exposierte Felder => 0 Zeilen unabhaengig vom Wert (1 vs True war
  ein Sekundaerbefund: Dateikopf zitierte die True-Praezedenz der STANDARD-Typen,
  schrieb aber 1).
- **Haus-Praezedenz uebersehen in Phase 5**: SCRUM521_Schluesselkunden_Gruppen
  (2026-12-10) hat EXAKT denselben Befund gemessen und mit Account-CRT geloest
  ("der Standard-Typ AccountList exposelt die neuen Account-Felder nicht").
  Lehre: Precedent-Suche nach ROOT CAUSE, nicht nur nach Komponententyp.
- **Fix**: neuer Typ `SCRUM555_Referenzkonto` (base Account, Shape-Clone 521/483:
  sections/columns checkedByDefault/field/table + masterLabel); Report 2 stellt
  reportType um (`SCRUM555_Referenzkonto__c` — MIT __c-Suffix, Haus 532; Manifest-
  Member nackt), Tokens `Account$field`, Checkbox-Wert **1** (CRT-Praezedenz
  SCRUM483 — Standard-Typen nutzen True, Kontexte unterscheiden sich),
  timeFrameFilter dateColumn `Account$CreatedDate` (Haus 532: dateColumn muss
  Typ-Spalte sein), CreatedDate in die Typ-Sections aufgenommen.
- **Deploy-Reihenfolge**: Typ VOR Reports (Haus 532). Deploy Succeeded;
  **Report-ID stabil** (00OWU00000SNrmf2AD ueber Typ-Wechsel erhalten).
- **Evidenz**: Ground-Truth-SOQL = 1 Account; Report-Ausfuehrung via Analytics-API
  (GET /analytics/reports/{id}) => factMap `0!T` = **1 Zeile**: Electronics /
  Nur_Nennung / 2027-02-21 / Owner — exakt die Delta-Fixture des Testers.
  Report 1 laeuft fehlerfrei nach Filter-Entfernung.
- **Org-Version Report 2 carried** (Haus ADR-7): Org hat `dateGranularity Day` auf
  die Account$Name-Gruppierung ergaenzt (gleiches Muster wie Phase 5) — Org-Body
  uebernommen, Kommentar-Header via Script erneut angehaengt.

### Report 1 nach PO-Entscheidung 24985 (All-Zeit-Sicht)
- Hartcodierter Quartalsfilter (THIS_QUARTER/NEXT_QUARTER auf Gespraech_Datum__c)
  **ENTFERNT** (PO: "once a quarter" = Review-Rhythmus, nicht Daten-Scope;
  ad-hoc-Filterung bleibt User-Sache im UI). Reports ohne <filter>-Element sind
  Haus-gueltig (5 Prezedenz-Dateien). timeFrameFilter bleibt (breites All-Zeit-
  Fenster INTERVAL_CUSTOM 2000-2099). Beschreibung auf All-Zeit-Semantik umgestellt.
- **Name BEHALTEN** (SCRUM555_Referenznutzung_Quartal) — ID-Stabilitaet fuer
  Runde 2; Umbenennung = neue ID, Vorschlag liegt beim Architect.
- Aktenkorrektur Tester (Kommentar): der Quartalsfilter existierte bereits in
  c6916d0 und war im Dateikopf dokumentiert — Architect-Review-Punkt 1
  ("traegt den Filter NICHT") war unzutreffend; die Fragemusik zum Fast-Follow
  ist damit erledigt (PO haelt All-Zeit fuer richtig).

### D1-Status
- Architect-Entscheidung: Option 1 (App-Builder-UI-Schritt, User-Klick,
  Praezedenz 546). Artefakte in scratch/d1-prepared/ — ACHTUNG: Scratch wird
  nach 24h gepruned; Re-Anlage in ~2 Min aus Repo-Clone-Quellen
  (flexipages/Discount_Request_RecordPage + objects/Discount_Request__c/
  object-meta.xml actionOverrides-Form, Haus 508/509). Aktivierungs-Read-back
  = Tester-DOM-Probe in Runde 2 (CLI/record-ui zeigt die Platzierung nicht).
- **D1 AUSGEFÜHRT (User-Klick im Chat, nach dem Runde-2-Teilkommentar):** Panel
  auf `Opportunity_Record_Page` platziert und als Org-Default für Desktop
  aktiviert; rendert auf echtem Datensatz (User-Bestätigung). Offener Rest
  bleibt Tester-Runde-2: DOM-Read-back (Aktivierungs-Beweis), E2E-Spec,
  Apex-Re-Run, Coverage-Tabelle. Design Org-Setup-Schritt 2 nachgezogen
  (Commit a6ea07e, Architect-Konsequenz c).

## Runde 3 — SCRUM-558 (Panel "Invalid Date") — Fix 2026-12-24
- **Root Cause (Tester-messiert, am Code bestaetigt)**: Controller sendete
  `Zustimmung_Gueltig_Bis__c.format()` (Locale-String "23.12.2027"), LWC
  Zeile 38 parse mit `new Date()` -> "Invalid Date". Einzige `.format()`-Stelle
  im Controller (Sweep: keine weitere Date-Parallelen im Panel — myRequests/
  contact sind reine Strings).
- **Fix (gemessen, nicht angenommen)**: `String.valueOf(Date)` liefert im
  Test-Org exakt ISO `2027-12-23` (Probe 24.12. 07:38 UTC: SV=2027-12-23,
  FMT=23.12.2027) — Haus-Präzedenz SCRUM504LastContactController nutzt
  genau dieses Muster. RefRow.gueltigBis bleibt **String**, Zuweisung
  `String.valueOf(...)` mit Null-Guard; LWC-Zeile 46 unveraendert
  (`new Date(ISO).toLocaleDateString()`; Node-Check: '2027-12-23' parsebar →
  23.12.2027, '23.12.2027' → Invalid Date = Root-Cause-Beleg). Die im
  Zwischenstand verworfene Date-typigkeit ("Aura serialisiert ISO") war
  UNEVALUIERT und wurde verworfen — Wire-Format jetzt determiniert.
  Apex-Test `controller_verfuegbareReferenzenGleicheBrancheZuerst`:
  Wire-Formatpin ergaenzt (assertEquals ISO vs rows[0].gueltigBis).

### Deploy-Blocker 24.12.: Zeitfenster-Flake in ReferenzanfrageTest (4 Tests)
- Validate (RunSpecifiedTests ReferenzanfrageTest) war ROT im Fenster 00-08 UTC:
  Test-Runner devops-agent@cline.test = **Europe/Berlin** (gemessen per User-
  Query), Fixture-User = America/Los_Angeles (UTC in dieser Org abgelehnt —
  restricted picklist, Haus SCRUM-359). Dazwischen liegt "heute" der beiden
  Kontexte auf unterschiedlichen Kalendertagen.
- Betroffen (jeweils Schreiben in runAs(LA-User) vs. Vergleich mit
  Runner-"heute"): ac1 (Trigger-Default), g2 (Guard vergleicht
  Runner-Tag-1 gegen LA-Tag = gleich → nicht blockt), protokoll AC10
  (Writeback-Stempel), widerruf AC3. Fix-Muster: Kontext-Tag direkt in dem
  runAs-Block erfassen (ctxToday) und dagegen asserten; bei g2 Margin -2
  (laeuft in JEDEM Kontext als vergangen).
- erneuerungBatch-Test: Batch laeuft ohne runAs → Runner-Kontext → unveraendert
  (Audit-Kommentar ergaenzt). Quarter-Key-Grenze (CUR_KEY, L18) bleibt
  latentes Rand-Edge nur an Quartals-/Jahresgrenzen — bestehend, nicht
  Current-Failure.

- **Nebenbefund entschieden** (Tester delegierte an Developer/PO): Panel rendert
  jetzt Picklist-**Labels** statt API-Werte — Map aus den exakten Feld-Labels
  (Telefon -> Telefonat, Besuch -> Vor-Ort-Besuch, Nur_Nennung -> Nur namentliche
  Nennung); gilt fuer Spalte "Referenzart" UND Kontaktblock ("Vereinbarte
  Referenzart") — Konsistenz zum Report ( rendert dieselben Labels). PO kann
  in der Review ablehnen.
- **Jest-Test** (__tests__/default/lwc/referenzKundenPanel/, virtueller
  Apex-Mock in LAZY-DELEGATE-Form nach Haus commissionFinanceOverview —
  direkte Kapssel der Mock-Variable in der Factory liefert unkonfigurierte
  Stubs, gemessen): Regression-Pin "kein Invalid Date" + Label-Map +
  ISO-Parse. Gruener Lauf-WEG (gemessen): `npx sfdx-lwc-jest --
  __tests__/default/lwc` — `npm run test:unit` (Root-Jest-Config) zieht die
  Playwright-e2e-Specs mit rein und laeuft rot.

### SCRUM-558 Fix verifiziert (24.12. nach Deploy)
- Deploy: validate Succeeded (0AfWU00000eBQsz0AG); deploy start 31/31 Tests
  (ReferenzanfrageTest + SCRUM555FlsTest), 0 Failing. Commit 83c0c64, Push ok.
- Live-Probe (anon Apex als devops-agent, Opportunity 006WU00000VwfTyYAJ):
  3 Zeilen — Alpha/Telefon/**2027-12-23**/same=true,
  Delta/Nur_Nennung/**2027-02-21**/same=true, Beta/Besuch/**2027-01-22**/
  same=false. Datums-Werte deckungsgleich mit der Bug-Ground-Truth;
  Wire-Format jetzt ISO (von new Date() parsebar — Node-Check:
  '2027-12-23' → 23.12.2027 de-DE). AC4-Reihenfolge unveraendert.
- Jest-Duruchlauf: Panel-Test gruen, Suite gesamt 19/19 Tests. VORBEFUND:
  Suite scr428ContactForm rot seit Bestand (jest.mock-Factory ohne
  mock*-Praefix → "out-of-scope variables"; bekannt, User-Ticket 24.09) —
  nicht von diesem Fix betroffen; CI laeuft Jest nicht (Jobs: Metadata/
  Apex/Lint-advisory/README/Drift).

### SCRUM-559 (24.12., nach Architect 25003 — Head bfecda8 nicht final)
- **Cause (Tester-Beleg + eigene Messung):** AutoNumber wird nach Insert NICHT
  ins In-Memory-Objekt zurueckgeschrieben (Repro im Ticket: `insert r;` →
  `r.Name == null`, Re-Query liefert RAQ-0004) → Controller
  (ReferenzAnfrageController Z.134) haengt "null" in die Erfolgs-Meldung.
- **Lehre (gemessen am roten Validate):** AutoNumber-/Name-Felder sind in Apex
  NICHT writeable — `r.Name = ...` wirft "Field is not writeable:
  Referenzanfrage__c.Name". Fix daher: `createRequest` gibt das re-gequeryte
  Record zurueck (Id/Name/Account__c/Opportunity__c/Status__c/CreatedDate),
  Controller bleibt unveraendert. Alle Test-Caller verwerfen den Rueckgabewert
  (geprüft), Controller nutzt nur Name → Teil-Record gefahrlos.
- **Regression-Pin:** Erfolgspfad-Test
  `controller_getMyRequests_und_requestReferenceErfolg` assertiert jetzt
  `message.contains('RAQ-')`.
- **Manifest:** `manifest/scrum559-fix.xml` (Service + Test) — das alte
  `manifest/package.xml` ist das Smartphone-Erblech ("No source-backed
  components") und fuehrte den ersten Fehlversuch herbei; Haus-Muster fuer
  Fixes ist ein ticket-eigenes Manifest (vgl. scrum555-phase6b-fix.xml).
- **Deploy:** validate Succeeded (0AfWU00000eBSYD0A4, RunSpecifiedTests
  ReferenzanfrageTest), deploy start: **Passing 26 / Failing 0 / Total 26**
  (ReferenzanfrageTest — der RAQ-Pin lief auf echtem deployten Code;
  SCRUM555FlsTest unveraendert/ungenotigt, laeuft in CI-Runde).
- **Live-UI-Probe bewusst NICHT gefahren:** ein Probe-Request auf einer
  Fixture-Opportunity wuerde Delta ("nie angefragt", Report-2-Ground-Truth)
  bzw. Alpha (E2E-Flow) mid-round verfaelschen — die UI-Bestaetigung haengt
  an Runde 3 (E2E-Spec klickt "Anfragen" durch).
- **Commits:** 9981f2d (erster Ansatz, rot im Validate: Name nicht writeable),
  b0eb35a (Korrektur: re-gequerytes Record + Manifest), Doku-Commit folgt —
  der Branch-HEAD nach dem Doku-Commit ist der kombinierte Review-Head.
