# SCRUM-504 Notizen (Tester) — harterkämpfte Befunde

Branch `feature/SCRUM-504-last-contact`, Worktree `/home/fino/Desktop/SoftwareProjects/Salesforce/scr504-wt`
(bestehender Branch-Worktree, clean, Head `0153aee` = PR-Head; NIEMALS den Shared Checkout wechseln).

## Org-Zustand (Readback 2026-12-05, alle Befehle gelaufen)

- Felder existieren: `Last_Contact_Date__c` (Date), `Last_Contact_Channel__c` (Picklist),
  `Last_Contact_By__c` (Text 255) — Tooling-Query FieldDefinition ✓
- PSA: BEIDE PS (`SCRUM504_LastContact`, `SCRUM504_LastContact_System`) zugewiesen an
  `devops-agent@cline.test` (CLI-User = meine UI-Session) UND
  `meerwais.osmani@resourceful-bear-6f1u4j.com` (menschlicher Test-Account) ✓
- FlexiPages deployt: `SCRUM504_Attention_List` (AppPage), `SCRUM504_LastContact` (RecordPage).
  **Aktivierung der RecordPage = User-/DevOps-Aktion (Setup-UI, Haus 460): deployt ist nicht
  aktiv** → Widget-Fälle (a)/(b)/(d-UI) ggf. nicht fahrbar; Eigencheck: RecordPage probeiren.
- WebLink-SOQL: `DeveloperName` existiert NICHT → `Name` (Dev-Notiz 19). Meine Query mit
  `Name LIKE` lieferte trotzdem Fehler-JSON (KeyError result) — WebLink-Readback bleibt beim
  Developer-Readback (Kommentar 24261); Liste fahre ich über die Route, nicht den WebLink.
- CronTrigger: Tooling-Query nicht supported (Dev-Notiz 16); Developer hat via Apex-SOQL
  gelesen: Job `08eWU00000w1yQmYAI`, `0 0 3 * * ?`, WAITING ✓ (nicht re-proben).

## LWC-Kontrakte aus dem Quelltext (Locator-Basis, IM MERK probingt)

- Liste `scr504AttentionList`: Card-Title „Kunden mit Handlungsbedarf";
  `data-testid="scr504-list"` (Tabelle), Kopfzeile Kunde|Letzter Kontakt|Kanal|Von|Tage;
  Zeilen-Button `data-testid="scr504-row-account"`;
  Empty `scr504-empty` „Keine Kunden mit Handlungsbedarf";
  NO_ACCESS `scr504-no-access` „Kein Zugriff auf die Kundenliste.";
  Error `scr504-error`.
  **null-Datum rendert `—`** (dateDisplay UND daysSinceDisplay) — „Nie kontaktiert" als Text
  steht NUR im Widget → AC3-UI-Text ist widget-blockiert; in der Liste = `—`-Zeile,
  Reihenfolge nie-zuerst prüfbar.
- Widget `scr504LastContact`: `scr504-never` „Nie kontaktiert", Badge `scr504-badge`
  „Handlungsbedarf", Daten `scr504-date/-channel/-by`, NO_ACCESS „Kein Zugriff auf die Kontaktdaten."
- Route Liste: `/lightning/cmp/c__scr504AttentionList` (Dev-Notiz 18: 497 bounced auf
  `/lightning/c/<DevName>`; hier exakter API-Name — Casing beim ersten Öffnen verifizieren).

## Dev-Test-Abdeckung (gelesen, ich fahre sie frisch)

- `SCRUM504AttentionListTest`: ac2 Boundary (90 nein/91 ja/never ja, Widget+Liste),
  ac5 fremd raus, ac7 inaktiv raus, ac6 Sortierung (never, d120, d95, Tie A/Z),
  **ac8 runAs ohne PS → beide Methoden NO_ACCESS**, Datenfelder/Kanal-Labels, notFound.
  ACHTUNG: ac2 enthält „TEMPORAERE DEBUG-INSTRUMENTIERUNG" im Assertion-Text (kommentar 24261
  nicht erwähnt) — kosmetisch, im Comment benennen.
- `SCRUM504LastContactFlsTest`: 4 Felder unsichtbar ohne PS; sichtbar+read-only mit Read-PS.
- `SCRUM504LastContactTest`: Handler/Trigger/Batch/Scheduler, 600-Aktivitäten-Limits (AC9),
  All-Day-Regeln. Gesamt 27/27 (Dev; CI RunAllTestsInOrg grün auf Head).

## Arbeitsregeln hier

- node_modules fehlt im Worktree → Symlink auf Shared-Checkout (`ln -s
  ../FirstSalesforceProject/node_modules node_modules`), package.json identisch (gemessen).
- Session-User der UI-Tests = CLI-User `devops-agent@cline.test` (frontdoor.jsp via
  globalSetup, storageState). Liste zeigt NUR eigene Kunden → Fixtures ohne OwnerId anlegen
  (OwnerId = CLI-User).
- Seeding/Testdaten sind Test-Artefakte (Design: „Seededaten werden vom Tester angelegt und
  bereinigt") — 501-Task-Fixture für AC9 via `sf apex run -f <datei>`; Bereinigung danach.
- AC9-Schwellen: Vorschlag Architect (≤6 SOQL ≤1 DML recompute; Controller ≤1 SOQL/Methode;
  E2E-Render <3 s) — **PO hat im Ticket NICHT bestätigt** (offener Punkt Design) → messen
  und als Vorschlag-Wert reporten.

## Befunde Runde 1 (2026-12-05, Seed + Widget-Check + Wände)

- **Widget-Aktivierung (EIGENE Messung, ariaSnapshot auf lebender Recordpage
  001WU0000242xNGYAY):** Karte „Letzter Kontakt" = FALSE, „Nie kontaktiert" = FALSE,
  Badge = FALSE, Details-Tab = TRUE → FlexiPage deployt, NICHT aktiv. Widget-E2E-Fälle
  (a)/(b)/(d-UI) blockiert bis Setup-UI-Aktivierung (User-/DevOps-Aktion, Haus 460,
  Architect 24294 (2)). Liste läuft OHNE Aktivierung (Route verifiziert).
- **Task.Type-Wand (ZWEI Routen, wie Haus-Regel):** (1) Anonymous-Compile:
  `Field does not exist: Type on Task`; (2) CLI-SOQL `SELECT Type FROM Task` →
  `No such column 'Type' on entity 'Task'` (Status dagegen ok, 1 Zeile). **Runtime-Wand
  existiert NICHT:** Developer runOnce 0 Errors/325 Accounts UND mein Event-Seed hat den
  Trigger-Handler (der Type in seiner SOQL selectet) sauber durchlaufen → Seed muss über
  EVENTS laufen (kein Type-Feld, zählt als Kanal Meeting), nicht über Tasks.
- **DateTime-Baumfällte im Anonymous (je ein Zyklus):** `Date.formatGmt()` existiert NICHT,
  `DateTime.valueOfGmtime(String)` existiert NICHT, `Date.toInstance()` existiert NICHT,
  `Date.format(String)` existiert NICHT. **Haus-Muster (aus SCRUM504LastContactTest:52
  gegrepet):** `DateTime.newInstance(date, Time.newInstance(0,0,0,0))` + `addHours(n)`.
  Regel: vor dem nächsten Rateversuch REPON — drei Fehler kosten drei Zyklen.
- **Seed live verifiziert (Readback via Controller, identischer User/Tag):**
  FIXTURE_ACCOUNTS=9, BIG_EVENTS=501, BIG date=2026-09-05 chan=Meeting by=devops-agent,
  LIST status=OK count=317. Fixture-Positionen: NEVER 139 (d=null days=null),
  D120 312 (120), CHAN 313 (100, E-Mail, „Tester Seed Name"), D95 314 (95),
  BIG-501 315 (91, Termin, devops-agent), D91 316 (91). D90/INACT/FOREIGN fehlen ✓.
  Tie-Break 91: BIG < D91 (Name aufsteigend) ✓ — deckt sich mit AttentionListTest ac6.
- **Liste rendert ALLE Zeilen (317)** — kein Pagination im LWC; Timing-Messung
  (AC9) = Shell-sichtbar → letzte Fixture-Zeile sichtbar.
- Spec + Seed/Cleanup-Apex: `tests/e2e/SCRUM-504-last-contact.spec.ts`,
  `tests/e2e/scr504-seed.apex` (idempotent: delete-then-insert), `tests/e2e/scr504-cleanup.apex`.
  Cleanup nicht schlucken (Fixture-Leck = Haus 497-Lektion).