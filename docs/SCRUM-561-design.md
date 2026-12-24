# SCRUM-561 — Gutmachungs-Geste (Goodwill): Authoritative Build Spec

Architect-Agent, 2026-12-24. Repo-Stand beim Survey: `origin/master` @ `a1702d0` ([SCRUM-560]).
Dieses Dokument ist die verbindliche Build-Spec; der Jira-Kommentar ist nur Zustellung.

## Goal

Servicemitarbeiter erfassen Gutmachungs-Gesten (Goodwill) auf einem Case — Typ, Wert, Grund,
Zusagedatum — mit Schwellwert-Freigabe (Teamleiter), Überfälligkeits-Erinnerung und
Monatsübersicht; alle internen Nutzer sehen alle Gesten eines Kunden, Vertrieb nur lesend.

## Komponenten

1. **Objekt `Goodwill_Geste__c`** (Label „Gutmachungs-Geste", Plural „Gutmachungs-Gesten")
   - `sharingModel`: **ReadWrite** — Begründung ADR-2.
   - AutoNumber-Name: `GG-{0000}`, Label „Geste-Nr." (House-Shape `FU-{0000}` / `DRQ-{0000}`).
   - `enableActivities=false`, `enableHistory=true`, `description` mit Ticket-Bezug.
   - Felddesign (API-Name — Typ — Pflicht — FLS-Hinweis):
     | Feld | Typ | Details |
     |---|---|---|
     | `Case__c` | Lookup(Case) | required=true; Label „Case" |
     | `Account__c` | Lookup(Account) | required=false (Trigger füllt aus Case); Label „Kunde" |
     | `Geste_Typ__c` | Picklist | `Gutschrift`, `Servicebesuch`, `Ersatzteil`; required=true |
     | `Wert_Euro__c` | Currency(18,2) | required=true; House-Shape `Open_Value__c` (precision 18, scale 2) |
     | `Grund__c` | Text(255) | required=true; Freitext — **keine PII** (PO-Datenklassifizierung; Help-Text im Label/Description) |
     | `Zusagedatum__c` | Date | required=true |
     | `Status__c` | Picklist | `Freigabe ausstehend` (default), `Zugesagt`, `Abgelehnt`, `Erledigt`; required=true |
     | `Freigeber__c` | Lookup(User) | von Trigger bei Entscheidung gesetzt |
     | `Freigabedatum__c` | DateTime | von Trigger bei Entscheidung gesetzt |
     | `Ablehnungsgrund__c` | Text(255) | Pflicht when Abgelehnt (Guard, nicht ValRule — ADR-5) |
     | `Erledigungsdatum__c` | Date | von Trigger bei Status→Erledigt gesetzt |
     | `Ist_Ueberfaellig__c` | Formula(Checkbox) | `AND(ISPICKVAL(Status__c,"Zugesagt"), NOT(ISBLANK(Zusagedatum__c)), Zusagedatum__c < TODAY())` |
   - **Layout** `Goodwill_Geste__c-Gutmachungs-Geste Layout.layout-meta.xml` (Classic, House-Shape):
     alle Felder; `Account__c`, `Freigeber__c`, `Freigabedatum__c`, `Erledigungsdatum__c`,
     `Ist_Ueberfaellig__c` Lesespalten.
   - **Tab** `Goodwill_Geste__c.tab-meta.xml` (needed for report/list access + App navigation).
   - **Related List on Account**: via `Account__c` Lookup → „Gutmachungs-Gesten" auf Account-Layout
     (Bestehendes Account-Layout delta; keine neue Layout-Datei erfinden — House: Layout-Dateien
     nur für neue Objekte, Account-Änderungen als Delta auf master-Stand).

2. **Trigger `GoodwillGesteTrigger`** (before insert, before update, after insert)
   → **Handler `GoodwillGesteHandler`** (alle Logik dort, Trigger = dünne Delegation — House-Shape
   `FollowupObligationTrigger`/`CaseOpenCountTrigger`):
   - **before insert**:
     a. `Account__c` aus Case füllen: SOQL `SELECT Id, AccountId FROM Case WHERE Id IN :caseIds`
        (eine Query pro Kontext, bulkified).
     b. Initialstatus: `Wert_Euro__c > 100` ODER 12-Monats-Summe des Accounts > 500 →
        `Status__c = 'Freigabe ausstehend'`, sonst `Status__c = 'Zugesagt'` (AC2: ohne
        zusätzliche Freigabe gilt sie sofort).
     c. 12-Monats-Summe: eine Aggregate-Query
        `SELECT Account__c, SUM(Wert_Euro__c) s FROM Goodwill_Geste__c
         WHERE Account__c IN :accIds AND CreatedDate = LAST_N_MONTHS:12
         AND Status__c IN ('Zugesagt','Erledigt') GROUP BY Account__c`
        (PO-Annahme A1 bestätigt: zugesagt+erledigt zählen, abgelehnt NICHT, ausstehend NICHT —
        „ausstehend" ist noch kein Versprechen; ADR-3).
   - **before update — Guard `GoodwillGesteGuard`** (in derselben Handler-Klasse, Methode
     `handleBeforeUpdate(new, oldMap)`):
     a. **Freigabe-Entscheidung** (`Status__c` → `Zugesagt`/`Abgelehnt`): nur
        Teamleiter-PS-Inhaber ( discriminator — ADR-4). Prüfung:
        `SELECT AssigneeId FROM PermissionSetAssignment WHERE PermissionSet.DeveloperName =
        'SCRUM561_Goodwill_Teamleiter' AND AssigneeId = :UserInfo.getUserId()` (eine Query).
        Sonst `addError('Nur die Teamleitung kann Gesten freigeben oder ablehnen.')`.
        Bei →`Zugesagt`: `Freigeber__c = UserInfo.getUserId()`, `Freigabedatum__c = DateTime.now()`.
        Bei →`Abgelehnt`: `Ablehnungsgrund__c` muss gefüllt sein, sonst `addError`
        (Guard, keine ValRule — ADR-5). `Freigeber__c`/`Freigabedatum__c` werden auch bei
        Ablehnung gesetzt (wer hat entschieden).
     b. **Erledigt-Markierung** (`Status__c` → `Erledigt`): nur Owner (`OwnerId`) oder
        Teamleiter-PS-Inhaber; nur aus `Zugesagt` (ausstehend/abgelehnt → nicht erledigbar,
        addError). `Erledigungsdatum__c = Date.today()` (Trigger-Write).
     c. **Fremde Gesten unveränderlich** (PO-Annahme A2): Jede andere Feldänderung an einer
        fremden Geste (User ≠ `OwnerId` und ≠ Teamleiter) → `addError`. Eigene Gesten:
        intake-Felder (`Geste_Typ__c`, `Wert_Euro__c`, `Grund__c`, `Zusagedatum__c`, `Case__c`)
        vom Owner änderbar, solange Status ∈ {`Freigabe ausstehend`, `Zugesagt`}; nach
        `Erledigt`/`Abgelehnt` gesperrt.
     d. **Wert-Integrität**: ändert der Owner `Wert_Euro__c` bei Status `Zugesagt` und
        gilt jetzt `Wert > 100` ODER Account-Summe > 500 → Status zurück auf
        `Freigabe ausstehend` (Re-Evaluation, eine Aggregate-Query), `Freigeber__c`/
        `Freigabedatum__c` geräumt. Schließt die Lücke „erst 100 € anlegen, dann auf 500 € ändern".
     e. Teamleiter darf intake-Felder fremder Gesten NICHT ändern (nur Freigabe-Felder) —
        Teil von c.
   - **after insert**: keine Rollups nötig (Account-Übersicht = Related List + Report, ADR-6).

3. **Scheduler `GoodwillReminderScheduler`** (Schedulable) + **`GoodwillReminderBatch`**
   - House-Shape exakt `CaseReminderScheduler`/`CaseReminderBatch` (SCRUM-436) bzw.
   `OpportunityOverdueScheduler` (SCRUM-390): Scheduler startet nur den Batch, Cron in Doku.
   - Batch: `SELECT ... FROM Goodwill_Geste__c WHERE Ist_Ueberfaellig__c = TRUE` — Formula
     ist im SOQL-WHERE nicht indexierbar → stattdessen explizit:
     `Status__c = 'Zugesagt' AND Zusagedatum__c < TODAY()` (TODAY() im SOQL ist legitim und
     zeitzonen-stabil für Date-Felder; der Date-vs-DateTime-Fall aus SCRUM-390 betrifft
     DateTime-Felder, hier reines Date — dokumentiert im Batch-Header).
   - **Erinnerung (O1-Entscheidung: In-App, ADR-7)**: pro Owner EIN FeedItem (Chatter) mit
     Liste überfälliger Gesten + Links — House-Shape `OpportunityOverdueNotification`
     (Queueable) bzw. direkter FeedItem-Insert im Batch (445 nutzt FeedItem-Insert im Handler).
     Entscheidung: **FeedItem-Insert direkt im Batch** (eine Query, ein DML-Satz; Queueable
     nur bei >200 Gesten nötig — nicht deriviert aus AC). Betreff:
     „Überfällige Gutmachungs-Geste(n): bitte erledigen oder nachziehen."
   - **Teamleiter-Sichtbarkeit (AC7, 2. Teil)**: kein zweiter Kanal — Teamleiter sehen
     überfällige Gesten über (a) Related List/Report mit Filter `Ist_Ueberfaellig__c = TRUE`
     und (b) das Monatsübersicht-Report (Enthält Spalte). Explizit KEINE Benachrichtigung an
     Teamleiter (PO-Text: „der Teamleiter soll es sehen können" — Sichtbarkeit, nicht Pflicht-Benachrichtigung).
   - **Cron**: `0 0 5 * * ?` (05:00 täglich). Reserviert laut Haus: 01:00 (436), 02:00 (388),
     03:00 (417/504), 04:00 (442), 06:00 (390) → 05:00 frei.
   - **Org-Schritt (Developer, Test-Org)**: `System.schedule('SCRUM-561 GoodwillReminder',
     '0 0 5 * * ?', new GoodwillReminderScheduler());` — Scheduled Jobs sind Laufzeit-Objekte,
     kein Deploy legt sie an (House-Befund SCRUM-436). **DevOps wiederholt in Prod beim Release.**
   - Test-Hook: Batch-Logik in `GoodwillReminderBatch.runOverdueReminders()` extrahiert
     (testbar ohne Schedule); `@testVisible`-Zähler für gesendete FeedItems.

4. **Permission Sets** (alle `SCRUM561_`-Präfix, House-Naming; **nie Profil-Änderung**):
   - `SCRUM561_Goodwill_Service`: Object CRUD Goodwill_Geste__c (Create/Read/Edit, **kein Delete**
     — House 459: Delete nur SysAd... hmm, actually 459 says nobody deletes; same here) +
     Case/Account Read (bestehen bereits über andere PS/Profile — **nicht** duplizieren;
     nur Goodwill-Objekt-Permission + Felder).
     fieldPermissions editable=true: `Geste_Typ__c`, `Wert_Euro__c`, `Grund__c`, `Zusagedatum__c`,
     `Case__c`, `Status__c` (siehe System-PS-Logik unten!), `Ablehnungsgrund__c` FALSE.
     visible=true auf ALLE neuen Felder.
   - `SCRUM561_Goodwill_Teamleiter`: wie Service, PLUS editable=true auf `Status__c`-Entscheidung
     ist kein FLS-Problem (gleiches Feld) — der Unterschied liegt im Guard (PSA-Query), NICHT in FLS.
     Teamleiter-PS = object CRUD wie Service + `Ablehnungsgrund__c` editable=true.
     **Discriminator-Architektur**: Da `Status__c` für Service UND Teamleiter FLS-editierbar sein
     muss (Trigger-Write im User-Kontext, House 442/445/505), trennt FLS nicht nach Rolle —
     die Trennung erfolgt im Guard (PSA-Query). Das ist gemessen korrekt (459: „AC-6 is
     enforced by GuardTrigger, not by FLS") und testbar (runAs).
   - `SCRUM561_Goodwill_Vertrieb`: object Read **only** (allowCreate=false, allowEdit=false),
     fieldPermissions visible=true, editable=false auf allen Lesespalten (AC9).
   - `SCRUM561_Goodwill_System`: editable=true EXAKT auf die Trigger-geschriebenen Felder
     `Account__c`, `Status__c`, `Freigeber__c`, `Freigabedatum__c`, `Erledigungsdatum__c`
     (House 442/445/505: Trigger-Write läuft im FLS-Kontext des savedenden Users).
     **Zuteilung**: an alle Nutzer, die Gesten anlegen/entscheiden (Service + Teamleiter) —
     also dieselben Zuweisungen wie die Service-/Teamleiter-PS (Test-Org: devops-agent +
     Meerwais Osmani, House-Regel). Vertrieb erhält die System-PS **nicht** (schreibt nie).
   - `SCRUM561_Goodwill_Read` (für PO/Nutzer-Report-Zugang + Vertrieb-Konsolidierung):
     visible=true auf alle Felder, object Read. — **Entscheidung**: Vertrieb-PS und Read-PS
     werden ZUSAMMENGEFASST zu einer Read-PS? Nein: PO verlangt „Vertrieb sieht am Kunden,
     kann aber nichts ändern" und „PO und Nutzer: Read plus Zugriff auf Monatsübersicht" —
     gleiche Rechte → **eine** `SCRUM561_Goodwill_Read`-PS für Vertrieb + PO + alle, die nur
     sehen sollen. (Vier PS total: Service, Teamleiter, Read, System.)
   - **FLS-Gate-Regel** (fls-gate.py): JEDES neue Feld bekommt in mindestens einer PS einen
     `fieldPermissions`-Eintrag (visible), außer required-Felder (Gate exemptet required —
     gemessen SCRUM-505: Plattform verweigert fieldPermissions auf required-Feldern;
     required-Felder sind via Object-CRUD lesbar/beschreibbar). `Case__c`, `Geste_Typ__c`,
     `Wert_Euro__c`, `Grund__c`, `Zusagedatum__c`, `Status__c` sind required → **keine**
     fieldPermissions-Einträge für diese (würde Deploy ablehnen); alle nicht-required-Felder
     (`Account__c`, `Freigeber__c`, `Freigabedatum__c`, `Ablehnungsgrund__c`,
     `Erledigungsdatum__c`, `Ist_Ueberfaellig__c` (Formula — ohnehin nicht setzbar)) bekommen
     visible-Einträge in Service/Teamleiter/Read/System-PS wo sinvoll.
     ⚠️ **Formula-Fields**: `fieldPermissions` auf Formula-Fields ist erlaubt (visible) —
     House-Check: 417/459-PS containing Formula? Verifizieren vor Deploy; falls abgelehnt,
     Eintrag weglassen (Formula ist via Object-Read sichtbar).

5. **Report + ReportType (O3-Entscheidung: Report, kein Dashboard — ADR-8)**:
   - `reportTypes/SCRUM561_GoodwillUebersicht.reportType-meta.xml` — House-Shape
     `SCRUM417_OpportunityHistory.reportType-meta.xml`: baseObject `Goodwill_Geste__c`,
     Section „Übersicht", Spalten: `Account__c.Name`, `Case__c.Case_Number` (Verify:
     Cross-Object-Spaltenname via Analytics API vor Deploy — `sf api request rest
     /services/data/v62.0/analytics/reportTypes/...` 404 =expired token, `sf api request`
     refreshed; House-Befund 394), `Geste_Typ__c`, `Wert_Euro__c`, `Grund__c`,
     `Zusagedatum__c`, `Status__c`, `Ist_Ueberfaellig__c`, `CreatedDate`.
   - `reports/Service/Goodwill_Monatsuebersicht.report-meta.xml`:
     - `<reportType>SCRUM561_GoodwillUebersicht</reportType>`, `<format>Summary</format>`,
       `<scope>organization</scope>` (House: alle Sales-Reports nutzen `organization`).
     - `<groupingsDown><field>Grund__c</field><sortOrder>Asc</sortOrder></groupingsDown>`
       (FLAT — House-Befund 394:嵌套 groupings rejected).
     - Filter: `CreatedDate` operator `equals` value `CURRENT_MONTH`? — **Verify**: Report-Filter
       für laufenden Monat = `CURRENT_AND_PREVIOUS_MONTH`? House-Shape für Monatsfilter nicht
       vorhanden → Developer verifiziert den korrekten operator/value via
       Analytics-API/Bestandsreport vor Deploy; Spec-Intent: **zeig den laufenden Monat**
       (Monatsübersicht „am Ende des Monats").
     - Summen: `Wert_Euro__c` als Summe (Summary-Format subtotalt Number/Currency-Felder
       automatisch pro Gruppe + Gesamt).
     - **Report-Level-Sharing** („für Service, Teamleitung, PO geöffnet" — AC8): NICHT im
       Source (House-Befund 394: report-level sharing ist Org-Schritt) → **Org-Schritt**:
       Report öffnen → Sharing → „Alle Salesforce-Benutzer" (oder Gruppen-Share).
       Owner-Dokumentation im Jira-Handoff an Developer (Test-Org) und DevOps (Prod).
   - Zweit-Report nicht nötig: Überfällige Sichtbarkeit (AC7) via ListView.

6. **ListView `Goodwill_Geste__c/listViews/Ueberfaellig.listView-meta.xml`**:
   - House-Shape `SCRUM468_Overdue`: filterScope `Everything`, filter
     `Ist_Ueberfaellig__c equals 1`, Label „Überfällige Gesten", Spalten: Name, Account,
     Typ, Wert, Zusagedatum, Owner. — AC7 „Teamleiter sieht den überfälligen Vorgang".
   - ⚠️ ListView ist in Test-Org via SOQL nicht querybar (`sObject type 'ListView' is not
     supported` — House-Befund 445); Verifikation via Retrieve oder UI.

7. **Test-Klassen** (PR-Gate, House-Shape 344/445/459):
   - `SCRUM561GoodwillTest` (Func-Tests, `@isTest`, Test-Org-User via `SeeAllData=false`):
     AC1 (Anlage+Persistenz), AC2 (auto Zugesagt bei ≤100 & Summe ≤500), AC3 (>100 →
     ausstehend), AC4 (Summe >500 → ausstehend auch bei Kleinbetrag), AC5 (Ablehnung+Grund,
     Guard ohne Teamleiter-PS → addError), AC6 (Erledigt → Datum), AC7 (Batch: überfällige
     Geste → FeedItem an Owner; Test via `Test.startTest/stopTest` + FeedItem-Query oder
     @testVisible-Zähler), Guard-Tests: fremde Geste unveränderlich (runAs), Wert-Integrität
     (Zugesagt + Wert-Change >100 → zurück auf ausstehend), Bulk-Test (200 Gesten,
     Assertion auf SOQL-Limits via `Limits.getQueries()`).
   - `SCRUM561GoodwillFlsTest` (House-Shape `SCRUM344DetailedCommentFlsTest`/`SCRUM420...FlsTest`):
     PRECONDITION (Object-Read vorhanden), NEGATIV ohne PS (visible=false bzw. 0-Zeilen
     SELECT unter runAs), POSITIV mit Service-PS (editable intake), NEGATIV Vertrieb-PS
     (readable, NOT updateable — `getDescribe().isUpdateable()=false` unter runAs, House
     420-Shafter), Teamleiter-PS (Ablehnungsgrund editable).
     **Mixed-DML-Regel** (Memory 438/442/483): Setup-DML (PSA-Insert, Temp-User) und
     Business-DML (Geste-Insert) in **getrennten Transaktionen** — PSA-Insert vor
     `System.runAs`, Geste-DML innerhalb runAs.
   - E2E (Playwright, Tester-Agent): AC1/AC8/AC9 UI-Teil — Spec `tests/e2e/SCRUM-561.spec.ts`,
     Frontdoor-Auth (House-Regel), kein `networkidle`, Locator via Probe.

## Architektur-Entscheidungen (ADR)

1. **Apex, nicht Flow** (House-Default + Ticket-Logik): Statusmaschine mit Guard-Logik
   (wer darf was), 12-Monats-Aggregate, Scheduler-Erinnerung, Wert-Integritäts-Re-Evaluation
   = branching-heavy + bulk-relevant → Apex. Flow nur für simple declarative Fälle; hier
  mehrfach wiederholte Deploy-/Schema-Probleme (House-Historie).
2. **OWD ReadWrite statt PO-Vorschlag Public Read Only**: Das Kernproblem ist Sichtbarkeit
   („Kollegen wussten nicht voneinander") — PRO gibt allen Read, aber auch dem Owner kein
   Edit (Owner-Edit nur bei Private/RW oder via Share). RW + FLS-Gates + Guard-Trigger ist
   das bewährte House-Pattern (Followup_Obligation__c = ReadWrite, SCRUM-459; Guard statt
   FLS für Rollenlogik, gemessen). Edit-Begrenzung erfolgt wie vom PO gefordert über
   FLS/PS + Guard, NICHT über Datensatz-Sichtbarkeit. Sharing-Modell-Auswirkung: neue
   Objekt-OWD, keine Änderung an Case/Account-OWD, keine Role-Hierarchy-Änderung.
3. **12-Monats-Summe**: kundenzentriert über ALLE Cases des Accounts (PO-O1 bestätigt),
   Fenster `CreatedDate = LAST_N_MONTHS:12`, zählt Status ∈ {Zugesagt, Erledigt}
   (PO-Annahme A1 bestätigt; „Freigabe ausstehend" zählt NICHT — noch kein Versprechen;
   Abgelehnt zählt nicht per A1). Schwelle: **streng > 500** (genau 500 → keine
   Pflicht-Freigabe; Wortlaut „über 500"). Gleiches für 100: **streng > 100**
   („Up to 100 … selbst"; genau 100 → self-Service). Kalkuliert im Trigger bei Insert
   und bei Wert-Änderung (Integrität), NICHT als persistiertes Account-Feld (kein
   Rollup-Drift; Related List + Report zeigen den Stand).
4. **Teamleiter-Discriminator = Permission Set** `SCRUM561_Goodwill_Teamleiter`:
   Es gibt in der Org keine Teamleiter-Profile/Rollen-Zuordnung (gemessen 24.12.2026:
   Profile = Standard-Set; UserRole-Records existieren, aber User-Role-Zuordnung nicht
   verifizierbar/ zugewiesen — House-Befund 457: Rollen unbesetzt). Der PSA-Query im Guard
   ist der Messbarkeits-Nachweis: Test erstellt Temp-User (Standard User), weist PS zu,
   runAs — NEGATIV-Test kann fehlschlagen (falsifizierbar, House-Regel). **SCRUM-467-Lektion
   angewendet**: Discriminator exists-by-design, nicht assumed. In Test-Org tragen beide
   reale User alle PS (House-Zuweisungsregel) → UI-Negativtests nur via runAs (House 445).
5. **Ablehnungsgrund-Pflicht via Guard, nicht ValRule**: ValRule kann nicht
   „nur when Teamleiter changed" prüfen und würde auch Trigger-/System-Writes blockieren;
   Guard gibt präzise Fehlermeldung + ist in runAs testbar. House-Präzedenz: 445 nutzt
   Guard-Trigger statt ValRule für Rolladen-Logik („ValRule-Formel kann keine Config lesen"
   analog: kann keine PSA-Mitgliedschaft lesen).
6. **Kein Account-Rollup-Feld**: „Was erhalten hat + was offen" wird bedient durch
   Related List (Account) + Report (Monat) + ListView (überfällig). Ein persistiertes
   12-Monats-Feld auf Account müsste nächtlich re-computiert werden (Fenster wandert) —
   Drift-Risiko ohne AC-Mehrwert. Falls PO das später will: eigener Ticket.
7. **Erinnerung = In-App FeedItem, keine E-Mail** (PO-O2): House hat zwei Präzedenz
   (OpportunityOverdueNotification = FeedItem/Chatter; CampaignOverBudgetNotifier = Email).
   Entscheidung FeedItem: (a)dominantes House-Pattern für Überfällig-Erinnerungen (436,
   390, 445), (b) keine E-Mail-Deliverability-Abhängigkeit in Test-Org, (c) Owner sieht
   es in Chatter + kann es als Erledigt-Hinweis nutzen. E-Mail als Followup-Ticket, falls
   PO es doch will.
8. **Report, kein Dashboard** (PO-O3): AC8 verlangt „Anzahl, Gesamtsumme und Gründe" —
   ein Summary-Report mit Grouping nach Grund + Currency-Subtotal liefert exakt das,
   ist source-deploybar und house-konform (9 Bestandsreports in `reports/`). Dashboard
   brächte Chart-Mehrwert ohne AC-Bezug + Additional Org-Steps. Report-Level-Sharing
   = Org-Schritt (nicht source-persistable, House 394).
9. **Name-Feld**: AutoNumber `GG-{0000}` — House-Konvention (FU-, DRQ-, HIST-Shape).
   API-Objektname Englisch (`Goodwill_Geste__c` — German-Hybrid wie House
   `Followup_Obligation__c`/`Monatsabschluss__c` mixed; Label deutsch).
   Feld-API-Namen Deutsch-mixed nach House (`Wert_Euro__c`, `Zusagedatum__c`).

## ⚠️ Befund (Repo-/Org-Analyse)

- **Shared Checkout steht auf `feature/SCRUM-424-first-response` mit fremden dirty Files**
  (AGENTS.md, SCRUM365OpenCasesCountTest.cls) — NICHT anfassen; diese Arbeit läuft in
  Worktree `feature/SCRUM-561-goodwill` von `origin/master` @ a1702d0.
- **Prod-Org Drift Gate**: Neue ValidationRules/Trigger auf Case würden fremde Testklassen
  rot machen (Memory 442) — dieser Entwurf fügt **keine** Case-Trigger/ValRule hinzu
  (nur neues Objekt) → Drift-Risiko minimal. Der Guard-Trigger läuft nur auf
  `Goodwill_Geste__c`.
- **fls-gate.py**: required-Felder sind von fieldPermissions exemptet (Plattform lehnt sie
  ab, gemessen 505) — PS-Design oben berücksichtigt das; nicht-required-Felder bekommen
  visible-Einträge.
- **Cross-Object-Report-Spalten** (`Case__c.Case_Number`): Name vor Deploy via Analytics-API
  verifizieren (House-Befund 394: nie raten).

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] Report-Monatsfilter operator/value (`CURRENT_MONTH` vs. Variante) → Developer
      verifiziert via Analytics-API/Bestandsreport (Spec-Intent: laufender Monat).
- [ ] Formula-Field in fieldPermissions (visible) deploybar? → Developer bei erster
      Deploy-Runde verifizieren; falls abgelehnt: Eintrag entfernen (Formula via Read sichtbar).
- [ ] E-Mail-Erinnerung als optionaler Followup → PO-Entscheidung bei Bedarf (neues Ticket).

## Test-Abdeckung Matrix (AC → Artefakt)

| AC | Func-Test | FLS/E2E |
|---|---|---|
| AC1 Anlage+sichtbar | `ac1_insert_persists_visible` | E2E UI |
| AC2 ≤100 & ≤500 auto | `ac2_auto_zugesagt` | — |
| AC3 >100 ausstehend | `ac3_ueber100_ausstehend` | — |
| AC4 Summe>500 ausstehend | `ac4_summe500_ausstehend` | — |
| AC5 Ablehnung+Grund | `ac5_ablehnung_grund` + Guard-Negativ | E2E |
| AC6 Erledigt+Datum | `ac6_erledigt_datum` | — |
| AC7 Überfällig→FeedItem | `ac7_batch_feeditem` | ListView (Retrieve-Verify) |
| AC8 Monatsreport | Report-Shape (Deploy) + Summen-Assert | Org-Sharing-Step + E2E |
| AC9 Vertrieb read-only | — | `FlsTest_vertrieb_readable_not_updateable` + E2E |

## Handoff

- Build-Spec: dieses Dokument (Commit SHA im Jira-Kommentar).
- Notizen: `docs/SCRUM-561-notizen.md` (gleicher Branch).
- Nächster: **Developer-Agent**, Spalte „Implementierung" (Status „In Bearbeitung").