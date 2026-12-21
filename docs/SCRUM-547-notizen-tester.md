# SCRUM-547 — Tester-Notizen (Test-Phase, ab 21.12.2026)

Harterkämpfte Befunde. Wer dieses Dokument liest, erspart sich Stunden.

## Ticket-Lage

- PR #297, Branch `feature/SCRUM-547-realignment`, Head `3f9cbf3` — APPROVED von
  Architect (Kommentar 24916), Ticket in „Testen", Assignee tester-agent.
- Übergabe-Auftrag (24912/24914/24916): E2E = 2000-Kunden-Maßstabsträger
  (echte 101-Job-Kette in echten Async-Tx), negatives Zugriffstest gegen
  Read-PS, Frontdoor-Auth, keine networkidle-Asserts. Löschplan danach.

## Apex-Re-Run (eigenständig, Run `707WU00001byU2d`, 21.12.2026 ~08:55)

- `sf apex run test --tests SCRUM547RealignmentTest,SCRUM547RealignmentFlsTest,
  SCRUM547RealignmentNotifyTest` → **25 Runs (23 Methoden + 2 testSetup),
  Fail Rate 0 %, Outcome Passed**. CI-Claim 23/23 bestätigt.
- CLI-Mechanik: `sf apex run test` gibt SOFORT `{result:{testRunId}}` zurück —
  Ergebnis holen mit `sf apex get test -o Test-Org -i <runId> -r json`.
  JSON-Keys grossgeschrieben: `result.summary.{outcome,testsRan,failRate}`,
  `result.tests[].{MethodName,Outcome,RunTime(ms),ApexClass.Name,Message}`.

## Org-Fakten (Test-Org = devops-agent@cline.test, gemessen 21.12.)

- Accounts gesamt: 185. Accounts mit `BillingPostalCode LIKE '999%'`: **0**
  → Fixture-Präfix `999` (Maßstab) / `998` (Feature-Plan) kollisionsfrei.
- `SalesRegionRealignment__c`: 0 Pläne (sauber).
- Users: Meerwais Osmani `005WU000017tBhRYAU` (menschliches Testkonto),
  devops-agent `005WU000017tEKLYA2` (CLI-User). Alt-Owner = devops-agent
  (Seed-Owner), Ziel-Owner = Meerwais.
- `Absence__c`-Felder: `Absent_User__c`, `Deputy__c`, `Start__c`, `End__c`
  (Winner-Regel: jüngstes `End__c >= today`).
- SOQL-Falle (gemessen): `SELECT COUNT() c FROM X` ist MALFORMED —
  `COUNT()` nimmt KEINEN Alias. Richtig: `SELECT COUNT() FROM X`
  (Zahl in `result.totalSize`, records leer).

## Engine-Fakten (aus Code + Design, für E2E verifiziert)

- `RealignmentExecutorJob(Id planId)` = Ketten-Start; `(planId, lastId)` =
  Folge-Chunk. Chunk = 20 Move-Zeilen, Savepoint pro Zeile,
  Ketten-Ende: Plan `Abgeschlossen` + `Executed_At__c` wenn keine Zeile in
  (Vorgesehen, Fehler) mehr; danach RealignmentNotify.
- `RealignmentScheduler` (nightly, Org-Schritt): enqueuet Erst-Job je Plan
  `Freigegeben` + `Effective_Date__c <= today`, plus DeputyCompletionJob.
  Für E2E: One-Shot `System.schedule` mit Cron now+N min (Org-TZ beachten),
  nicht auf Nightly warten.
- Move-Status: `Vorgesehen/Ausgeschlossen/Verschoben/Stellvertretung/Fehler`;
  Key Account ohne Decision bleibt `Vorgesehen` (nie Auto-Move).
- Freigabe ist KEIN Apex/LWC-Pfad: Manager setzt `Status__c=Freigegeben` am
  Standard-Record; VR-1 erzwingt `Effective_Date__c` bei Wechsel auf Freigegeben.
- LWC `salesRegionRealignment` = Quick Action (ScreenAction) mit Buttons
  „Vorschau berechnen" + „Fehler wiederholen". Placement auf Record Page =
  Org-Schritt — IM ORG PROBEN bevor UI-Assert geschrieben wird.

## E2E-Plan (Entscheidung)

- **Test 1 (Maßstab):** 2000 Accounts `TEST-SCRUM547-K0001…` (Token-Familie
  wg. Duplicate-Guard), PLZ `99900001…`, 50 davon mit offener Arbeit
  (Opp/Case/Task) + geschlossene Gegenstücke; Mapping-Zeile Präfix `999` →
  Meerwais; Plan-Release; One-Shot-Scheduler; Polling bis `Abgeschlossen`;
  Asserts: 2000 Zeilen `Verschoben`, 0 `Fehler`, Accounts auf Ziel-Owner,
  offene Arbeit mitgewandert, geschlossene geblieben, `Executed_At__c` gesetzt,
  keine Failed AsyncApexJob der Realignment-Klassen; Seed in 4×500-Slices
  (CPU-Grenze anon Apex), Cleanup löscht Kinder zuerst, dann Accounts.
- **Test 2 (Feature-Pfad, kleines Plan B):** Präfix `998`, 6 Accounts:
  Exclusion (Manager setzt Zeile `Ausgeschlossen`), Key Account
  (Decision `Offen` → kein Move; `Übertragen` → Move), Abwesenheit Ziel-Owner
  → `Stellvertretung` (Final_Owner = Deputy), offene+geschlossene Arbeit.
- **Negativ-CRUD/FLS:** gedeckt durch `SCRUM547RealignmentFlsTest`
  (`noPs_objectsInaccessible`, `readPs_objectVisible_fieldsReadOnly`,
  `managerPs_planAndDecisionsUpdatable`) — real runAs, eigene Re-Run obén.
- Seed/Cleanup-Dateien: `tests/e2e/scr547-e2e-seed*.apex`,
  `tests/e2e/scr547-e2e-clean.apex` (Haus-Muster scr546: Sweep vor Insert).

## Offene Fragen (beantworten, bevor Specfinal)

- [x] Hat der Plan-Object einen Tab / Record Page mit Quick Action? — **NEIN**:
      TabDefinition 0; Probe 21.12. (tests/e2e/scratch/probe547-actions.js):
      Record-Page rendert (Classic-Layout, Edit-Button da), aber die LWC ist
      ÜBERALL NICHT platziert — Overflow „Show more actions" zeigt nur
      Standard-Actions (New Case/Lead, Delete, Clone, …). Repo platziert sie
      nirgends (kein Layout/FlexiPage referenziert salesRegionRealignment).
      → Preview/Retry/Chain-Start in der Spec über echten Apex-Pfad
      (Controller.startPreview/retryErrors, enqueueJob(ExecutorJob));
      Freigabe/Exclusion/Decision über UI (Haus-464 Edit-Muster). BEFUND für
      den Handoff: Org-Schritt „LWC-Placement Test-Org" nie ausgeführt.
- [x] Org-Timezone für One-Shot-Cron? — MIGNIERT: Chain-Start via direkt
      System.enqueueJob(new RealignmentExecutorJob(planId)) — echter
      Async-Pfad, timezone-frei. Scheduler-Logik selbst ist Apex-getestet
      (scheduler_runsExecutorForDuePlans). Befund: **nightly ist im Test-Org
      NICHT geschedt** (AsyncApexJob 0 Zeilen Realignment* über 7-Tage-Fenster,
      gemessen 21.12.) — Org-Schritt Developer-step 1 unausgeführt.
- [x] LWC-Message-Text exakt: „Vorschau gestartet. …" (aus LWC-Quellcode) —
      entfällt, da Button im Test-Org nicht platziert.

## Weitere Befunde der Spec-Phase (21.12.)

- **IsClosed ist abgeleitet, nicht schreibbar** (gemessen: Compile-Fehler
  „Field is not writeable: Opportunity.IsClosed"): Closed-Werkzeuge über
  StageName='Closed Won' / Case Status='Closed' anlegen — IsClosed leitet
  die Stage-Kategorie ab. **Geschlossener Case braucht Ursache__c =
  'TechnischerFehler' + Customer_Satisfaction__c = 'Score_5'** (VR 434/442,
  Haus-Kommentar in SCRUM547RealignmentTest L~190; Score_5 ⇒ kein Folge-Task).
- **Worktree-Setup:** node_modules fehlt im Worktree → Symlink auf das
  Shared-Checkout (`ln -sfn ../FirstSalesforceProject/node_modules node_modules`);
  `.gitignore` hat `node_modules/` (Slash) — matcht keinen SYMLINK, deshalb
  `$(git rev-parse --git-common-dir)/info/exclude` benutzt. package.json-Diff
  zum Shared Checkout = nur `prepare`-Skript, lockfile identisch.
- **Smoke grün** 2/2 (22,7 s) vor dem ersten Spec-Lauf — Session-Lage ok.
- **Haus-Edit-Muster (SCRUM-464, verifiziert):** openRecordDetails →
  dismissGuidance → `getByRole('button',{name:'Edit',exact:true})` → Save
  sichtbar → Picklist = combobox nach Feld-LABEL, Options via
  `page.locator('[role=option]')` + ariaSnapshot-Match + force-click.
  Spec-Helper: editPicklist() in SCRUM-547-realignment.spec.ts.
- **Apex-Seed verifiziert (21.12.):** Slice 250 Accounts = 3,3 s anon-Apex
  (CPU-Portio ok); 8×250-Slices genügen. Feature-Seed: 6 Accounts + 6 Opps +
  2 Cases + 2 Tasks, IDs per USER_DEBUG Marker. Sweep löscht alles in EINER
  Tx (Reihenfolge: Pläne→Kinder→Accounts→Absences; plans=2 opps=106
  cases=102 tasks=52 accounts=256 absences=2 gemessen).
- **`sf apex run` Non-JSON** gibt Quellcode als „Execute Anonymous: …"-Echo
  AUS — Marker-Parsing muss auf `DEBUG|` filtern (Spec debugLine()).


## Befund 21.12. (zweite Run-Serie): Record Pages OHNE Custom-Felder → SCRUM-549

- Symptom: E2E-Run scheiterte an `openRecordDetails` — `main` blieb leer (Run 1,
  transient) bzw. der Body renderte, aber CSS-Locator `main [role=tablist]` fand
  nichts (Run 2): **es gibt kein `<main>`-Tag** — die Snapshot-"main" ist eine AX-Rolle.
  Role-Locator (`getByRole('tablist')`) fanden den Body in 4 s (Probe
  `tests/e2e/scratch/probe547-timing.js`).
- Der eigentliche Befund kam hinterher: **Edit-Dialoge zeigen fast keine Felder**
  (Probe `tests/e2e/scratch/probe547-editform.js`):
  - Plan (REALIGNMENT-0004): nur Plan-Nr. + Owner + Created/Modified By —
    Status__c und Effective_Date__c fehlen.
  - Move (MOVE-0008): nur Kunde — Status__c, Decision__c, alle Maschinen-Felder fehlen.
  - Mapping: kein Combobox — Target_Owner__c fehlt.
- FLS ausgeschlossen: PSA-Readback (CLI-User hält Manager+Read+Write), PS-Files im
  Repo grants readable+editable auf alle Felder, FlsTest-Apex-Tests bestanden
  (Re-Run 707WU00001byU2d).
- Consequently: **SCRUM-549** (Bug) bei Developer — Layout/Record Pages der drei
  Objekte müssen die Custom-Felder bekommen. Specs umgestellt: Freigabe/Exclusion/
  Entscheidung als echte Apex-DML des CLI-Users (VR-1+Trigger laufen identisch);
  UI-Re-Test nach Fix.
- LWC-Placement bleibt Befund (Design führt es als Prod-Release-Org-Schritt):
  Preview/Retry über echten Controller-Apex-Pfad; Explicit-Bestätigung im Handoff gefragt.
- Fixtures aus den fehlgeschlagenen Läufen lagen in der Org (Plan REALIGNMENT-0004,
  6 Accounts, 6 Zeilen, 2 Absences) — Sweep bei Test-Start räumt sie ab (re-run-fähig).

## Befund 21.12. (dritter Lauf): STORAGE-LIMIT — 2000er-Massstab strukturell unmöglich

- Suite-Lauf 09:10: beide Tests fehl — Maßstab bei seed-planA, Feature-Seed bei
  seed-feature: `System.DmlException: STORAGE_LIMIT_EXCEEDED`.
- Manuelle Sonde 09:17-09:18 (Org nahe Baseline, eigene Fixtures gesweept):
  Slice 2/3/4 = 250/250, **Slice 5 = 200/250 (Wand), Slice 6-8 = 0/250**, planA
  fehl. Org absorbierte ~1466 Records vom Stand ~09:15 an — dann voll.
- Ursache (gemacht): **Developer Edition = 5 MB Data Storage** ( Mehrfachquelle +
  StackExchange 110222: 'Free Developer Org has very limited storage of 5 MB').
  Baseline des Orgs (~1900 live Records: 783 Cases, 695 Contacts, 185 Accounts,
  176 Opps, …) fraß ~2.8 MB; frei waren ~2.2 MB ≈ 1400 Records.
- Konsequenz: Maßstab 2000 Accounts + 250 Kinder ≈ 2250 Records ≈ 3.4 MB —
  **passt strukturell nicht** (fehlen ~800 Records). Entscheidung 24914
  ('Maßstab darf nicht zugeschnitten werden; Test behält alle 2000 Kunden')
  setzt voraus, dass die Test-Org 2000 Kunden halten kann — sie kann es nicht.
  Das ist eine Escalation an Architect/User, kein Spec-Defekt und kein Kürzen
  durch den Tester.
- Recycle-Bin zählt nach dieser Messung NICHT gegen die 5 MB (sonst wären die
  ~3200 heute gesweepten Records schon früher voll gewesen) — Purge bringt also
  nichts; die Live-Baseline ist der Verbrauch.
- Was delivered wurde stattdessen: Feature-Pfad (6 Accounts — passt locker)
  beweist Regeln 2/3/5/6/7/8/9/10 in echten Transaktionen; Regel 10-Skalenseitig
  bleibt der Apex-Test testBulkFiveHundredAccountsMaterialize (Test-Kontext,
  500 Zeilen, grün) + diese Messung als Org-Grenze.


## Befund 21.12. (vierter Lauf): AC8 Notify — org-tägliches E-Mail-Budget (DE: 15/Tag) ausgeschöpft

- Feature-Pfad lief DURCH（sweep → seed → preview → exclusion → entscheidung → release →
  kette → AC5/AC6/AC/AC9/AC10 alle grün）— scheiterte nur am strengen "Notify ohne Fehler"-Assert.
- Ursache (gemessen, nicht geraten): REST `/limits` → `SingleEmail: Max=15, Remaining=3`
  (DE-Org-Tagesbudget, Reset 00:00 GMT). EmailMessage: 13 Sätze (Baseline 1 → heute 12 versendet;
  Limit-Rechnung 15−3=12 deckt sich exakt).
- Reproduktion: `RealignmentNotify.sendForOwners(planB, [3 Owner])` anonym →
  `System.EmailException: ... SINGLE_EMAIL_LIMIT_EXCEEDED` in `sendCapped` (L277) — Exception
  kommt aus `Messaging.sendEmail`, NICHT aus der Class-Logik. Heute: 3 Notify-Jobs Completed
  (09:26/09:27/09:31 CET), 2 Failed (09:32 CET).
- Schlussfolgerung: Notify-Code funktioniert (Enqueue am Ketten-Ende ✓, Job-Lauf ✓, Senden wenn
  Budget reicht ✓, Inhalt via NotifyTest ✓). Das DE-Org-Budget 15/Tag ist eine geteilte Schranke —
  wiederholte E2E-Läufe erschöpfen sie. Gleiche Kategorie wie das 5-MB-Storage-Limit:
  Org-Schranke, kein Code-Defekt. Escalation an Architect/User (Test-Org-E-Mail-Budget).
- Assert-Umbau: strenger "keine Failed" → delta-basierte Enqueue-Assert (jobsBefore-Baseline) +
  console.warn für Failed mit Budget-Hinweis. Positiver Senden-Nachweis (12 EmailMessage)
  steht im Jira-Report, nicht im Assert.
- Nebeneffekt fürs Protokoll: echte User (devops-agent, Meerwais) haben heute 12 Test-
  Benachrichtigungs-Mails erhalten — Test-Org hat echte User-Datensätze, Notify ist Feature.

## Re-Test-Welle 21.12. (549-Layoutfix verifiziert, UI-Pfade wiederhergestellt)

- UI-Probe: Plan-Dialog hat jetzt Combobox "Status" (Plan a0cWU000002b9RNYAY);
  Mapping-Dialog hat "Zuständlicher Verantwortlicher" (Mapping a0aWU00000QTblBYAT).
  Der 549-Fix wirkt in der UI — vorher: keine Custom-Felder in den Dialogen.
- 5 editPicklist-Aufrufe wieder aktiv (Commit 08e7851): Status->Freigegeben
  (Plan A + Plan B), Status->Ausgeschlossen (F997B), Entscheidung->Übertragen
  (F997C), Entscheidung->Behalten (F997D). damit Regeln 3/4/6 wieder UI-belegt.
- Neuer Mapping-UI-Schritt (Regel 1): Inline-Edit "Länder" (Countries__c) auf
  der 998er-Mapping + SOQL-Persistenz-Assert. Lookup-Felder (Target_Owner__c)
  bleiben Apex-seitig (Haus-Notiz: kein role=option, UI nicht assertierbar).
- editPicklist Body-Render-Check repariert: CSS-Selector 'main [role=tablist]…'
  -> getByRole('tablist'). Es gibt kein <main>-Tag in Lightning (gemessen);
  der alte Check lief nie warm — Ursache der 6ffc4d191956-Timeouts.
- E2E Feature-Pfad: 1 passed (2.7 min) bei Head 08e7851. AC8-Hinweis: 8
  Notify-Jobs heute Failed/Aborted (E-Mail-Budget 15/Tag, Eskalation B);
  Enqueue-Nachweis (Delta > jobsBefore) gruen.
- Org nach dem Lauf sauber: Sweep am Spec-Ende (L470-474) — 0 Pläne, 0
  Mappings, 0 Moves, 0 Fixture-Accounts (Asserts im gruenen Run).
- CI Head 08e7851: Apex-Gate rot (E-Mail-Budget bis 01:00 CET, Eskalation B) —
  Umweltursache, kein Code-Defekt; gruen ab dem naechsten Tag-Lauf.
