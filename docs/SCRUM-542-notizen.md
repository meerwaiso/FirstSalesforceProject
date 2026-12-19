# SCRUM-542 — Notizen (Architect)

Basis: origin/master @ c482c7e ([SCRUM-541] ... #279), Worktree `worktrees/SCRUM-542`,
Branch `feature/SCRUM-542-missed-call-streak`. Org-Probes: Test-Org, read-only, 2026-12-19.

## Befund-Log (alles gemessen, mit Probe-Route)

- **Task.Type existiert in Test-Org (API 68.0) — KORRIGUR 19.12., Fehldiagnose zurückgenommen:**
  Die ursprüngliche These „Type existiert nicht mehr" (drei Probe-Wege: GlobalDescribe-Map false,
  SOQL „Invalid field", Konstruktor-Compile-Fehler) war ein **FLS-Blindfleck**: alle drei Wege
  liefen als CLI-Benutzer ohne Feldrechte auf Task.Type. Gemessen 19.12.: Tooling-API
  FieldDefinition → `Type | Picklist`; deployte 62.0-Klasse (System-Kontext) → Werte
  `Call|Meeting|Other|Email` (alle aktiv). Deployte Klassen/Tests erzwingen keine User-FLS —
  deshalb kompilierte master und der Drift Gate #279 war grün.
- **Master kompiliert gegen Test-Org:** Die oben genannten vier Artefakte (413/504) referenzieren
  `Type` zu Recht. PR #279 (19.12.) CI grün: Apex-Job testet deployten Org-Code, nicht
  Branch-Code (Haus 438/517); Drift Gate für #279 = **skipped**.
  → Kein Bug-Ticket nötig; SCRUM-543/PR #282 (Subject-Umbau 413/504) als Fehldiagnose
  geschlossen (Jira 24807). Revert von 06532df = User-Entscheidung (offen, wartet auf Freigabe).
- **Ersetzbare Felder (gemessen via `sf sobject describe Task`, 39 Felder):**
  - `Subject`: Combobox-Picklist [Call, Email, Send Letter, Send Quote, Other] — in **Prod Freitext**
    (User-Befund), daher NICHT als Anruf-Prädikat (Decision 24809); Anruf-Identität = `Type`
  - `TaskSubtype`: [Task, Email, ListEmail, Cadence, Call, LinkedIn] — systemverwaltet (EAC/LinkedIn)
  - `CallType`: [Internal, Inbound, Outbound]; `CallDisposition`: String ohne Werte (unbrauchbar)
  - `Status`: [Not Started, In Progress, Completed, Waiting on someone else, Deferred] — KEIN „nicht erreicht"-Wert
- **Datenlage Test-Org:** Contact 694, Task 1 (System-Kampagnen-Task, WhoId=null, Status 'Not Started'),
  EmailMessage 0, Event 0. → Keine beobachtbare Rep-Call-Konvention in Daten; Regel muss designt werden.
- **Haus-Muster:** 413 = Contact-Level-Task-Trigger (WhoId 003-Prefix, dünner Dispatcher + Handler,
  mustWrite-Guard, „abgeschlossener Call" = realer Kontakt). 504 = Account-Rollup (WhatId, Event-Ende-Regel).
  403/413 ADR-5: FLS read-only PS (editable=false) + Trigger-Write funktioniert empirisch;
  505-Korrektur betrifft „Feld niemandem granted" (Read fehlt).
- **List-View-Shapes (master, gemessen):** Filter = `<filters><field>BARE_API_NAME</field><operation>equals</operation><value>`
  (Kritische_Kontakte); Spalten = `CONTACT.LAST_NAME` / `Contact.Feld__c` (AllContacts);
  Manifest-Shape 541: `<version>67.0</version>`, Member pro Typ.
- **Layout:** `force-app/main/default/layouts/Contact-Contact Layout.layout-meta.xml` (flaches layouts/-Verzeichnis,
  NICHT objects/Contact/layouts/). Repo trackt nur Classic → Lightning = Org-Step.
- **`objects/Task/` existiert nicht auf master** → Developer legt `objects/Task/fields/` an
  (Skill `salesforce-sf-deploy-standard-object-fields`; kein Task.object-meta.xml erfinden).
- **Transitions SCRUM (gemessen via jira_get_transitions):** 11=Zu erledigen, 21=In Bearbeitung,
  31=In Überprüfung, 41=Erledigt, 3=Deployment, 7=Release.
- **PO-Kommentar 24786:** Design-Fragen explizit delegiert („which record counts as a call /
  which events reset" → Architect); „three new Contact fields"; Edit nur Automation;
  kein Sharing-Change; Low classification.
- Probe-Route-Merkzettel: `sf apex run` hieredoc akzeptiert HEREDOC-Stdin; `sf data query`
  braucht --json für Parsing; GROUP BY auf Task-Spalten scheitert an nicht existenten Feldern.

## Stand

- Design fertig: `docs/SCRUM-542-design.md` (dieser Branch). Handoff an developer-agent folgt.

## Developer-Log (SCRUM-542-Implementierung, ab 2026-12-19)

- Branch `feature/SCRUM-542-missed-call-streak` @ e50acd7, Worktree `scr542-wt`.
- Alle 13 Design-Komponenten geschrieben: 4 Feld-XML (3 Contact + Task-Marker;
  `objects/Task/fields/` neu angelegt, KEIN Task.object-meta.xml), Handler +
  2 Trigger (Meta 62.0, Haus-Shape), PS (Read-only, editable=false, Shape 413),
  List View (Shape 1:1 aus Design), Layout (3 Readonly-Items an 413-Feld,
  `layouts/Contact-Contact Layout.layout-meta.xml` ~Zeile 131), 3 Manifeste
  (phase1 fields / phase2 automation / phase3 listview+layout, je 67.0),
  2 Testklassen (funktionstests + FlsTest 413-Shape mit Gate (c)).
- Test-Struktur: Setup-DML (User+PSA) strikt zuerst, alle Geschäfts-DML unter
  statischem runAs-Closer (MIXED_DML-Gate, SCRUM-442-Disziplin).
- Offener Messpunkt: Gate (c) „Trigger-Write unter Read-only-PS" — Haus-449-Notiz
  sagt „Read-PS edit=false kann von Trigger nie geschrieben werden", Design
  (403/413 ADR-5) sagt „funktioniert empirisch". FlsTest misst es; bei Rot gilt
  die Design-STOPP-Regel (kein stillschweigendes Edit-Recht).
- **Activity-Entity-Quirk (gemessen 2026-12-19):** Task-CustomField als
  Member `Task.Missed_Call_Counted__c` wird vom Org abgelehnt —
  `INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST: "Entity Enumeration Or ID: bad value
  for restricted picklist field: Task"`. Fix (Web-Evidenz StackExchange 19170/24583,
  + Validierung grün): Member **`Activity.Missed_Call_Counted__c`**, Source-Pfad
  **`objects/Activity/fields/`**. Task-Standardfelder bleiben `Task.X`.
  Das im Design zitierte Skill `salesforce-sf-deploy-standard-object-fields`
  existiert in dieser Profil-Bibliothek NICHT (skills_list: leer) — nichtauf
  Präzedenz berufen. Phase-1-Validierung nach Fix: 4 Felder Created,
  413-Test 16/16 grün.
- Test-Org-Datenlage für Vollsuite-543-AC2: RunAllTestsInOrg Job
  707WU00001bbPrL = 1037 ran / 1030 pass / 7 fail — alle 7 Reds aus Org-Resid-
  Diagnoseklassen ohne Master-Präsenz (SCRUM527ProbeAc8Test,
  SCRUM527ProbeRecomputeTest, ZZDiagWindowTest; git ls-tree origin/master: leer).
- **Trigger.new ist in After-Kontext READ-ONLY (gemessen 2026-12-19):**
  Feld-Zuweisung `t.Missed_Call_Counted__c = true` auf Trigger.new-Instance
  wirft `System.FinalException: Record is read-only` (413-Test
  openCall_thenCompleted_writesDate in Phase-2-Validierung). Fix: neue
  Instanzen `new Task(Id = t.Id, ...)` per Id bauen, dann update.
- **Event.AllDayEvent existiert nicht im Org-Wörterbuch (gemessen):**
  Compile-Fehler `Variable does not exist: AllDayEvent` (MissedCallStreakHandler
  201:22) — wie Task.Type in 543. Ende-Regel jetzt Haus-504-shape:
  beendet = EndDateTime <= now; EndDateTime == null && ActivityDate <= heute.
- **Agent_Field_Access = Haus-Mechanismus für Feld-Sichtbarkeit (gemessen):**
  Phase-1-Felder waren nach Deploy (Audit-Trail createdCF ×4, 12:17:58Z) per
  SOQL/describe für den CLI-User UNicht sichtbar — "No such column" auf Feldern,
  die existieren (Bekannter Failure-Mode, SCRUM-382/386/388/390/398/421/537/538).
  Fix: `python3 scripts/agent-field-access.py` (neu generieren: 359 Grants,
  +4 meiner Felder) dann `--deploy Test-Org` (merged Org-Kopie; Set ist pro Org
  einmal zugewiesen an devops-agent + Meerwais Osmani). CI-Regel
  (`agent-field-access.py --check --base`): JEDES neue Manifest, das Felder
  verschickt, muss Agent_Field_Access mitverschicken → in
  scr542-phase1-fields.xml nachgetragen. Quirk: Script-Read-back meldet
  "missing Activity.Missed_Call_Counted__c", SOQL `Task.Missed_Call_Counted__c`
  funktioniert aber — direkter SOQL-Beweis schlägt Script-Warnung.
- **CI #282 rot = ALREADY_IN_PROCESS, nicht Code:** Apex-Gate Stage 1 (Validate
  45/45) + Stage 2 (Sync, 6 Artefakte ok) GRÜN; Stage 3 scheiterte 12:11:26Z an
  `Test already enqueued 01pWU00000SW7Xk` — meine RunAllTestsInOrg-Vollsuite
  (Start 12:07:49Z) belegte die Test-Queue. Re-run erst nach eigenen Testläufen.
- **Validierungs-Coverage-Gate:** `deploy validate --test-level RunSpecifiedTests`
  erzwingt 75 % auf neue Komponenten — die 542-Tests müssen im Validate-Lauf
  dabei sein (val2b rot: Trigger 0 %, Handler 55 %).
- User-IDs (gemessen): devops-agent 005WU000017tEKLYA2, Meerwais Osmani
  005WU000017tBhRYAU. PS-Zuweisung (Handoff-Pflicht): SCRUM542_MissedCallStreak
  an beide + Read-back.- **FLS-Gate (CI, Luecke A):** Jedes neue Feld braucht einen fieldPermissions-
  Eintrag in einem fachlichen PS — Agent_Field_Access zaehlt NICHT, interne
  Marker-Felder sind nicht ausgenommen (PR #283 Smoke rot, Run 50487904196).
  Fix: Activity.Missed_Call_Counted__c als editable=false/readable=true in
  SCRUM542_MissedCallStreak (Commit a990a5b). Gate leitet die Referenzform aus
  dem Objektpfad ab (objects/Activity/fields/ -> "Activity.X__c"), prueft aber
  nicht den editable-Wert. Org-PS-Sync per --metadata-Deploy (NoTestRun).
- **Gate-(c)-Nachweis steht:** Trigger-Write unter Read-only-PS funktioniert in
  dieser Konstellation (33/33 gruen) — die Haus-449/453-Annahme ("Trigger-Write
  braucht Edit-FLS") gilt hier nicht; der 453-Fehler war vermutlich Cross-Object.
- **Stage 3a False-Positive (gemessen, Fix in scripts/agent-field-access.py):**
  Ein Activity-Entity-Feld (objects/Activity/fields/) wird von der Org als
  Grants auf BEIDEN konkreten Entitäten persistiert (Task.+Event.-Zeilen in
  FieldPermissions, nie eine Activity.-Zeile). Das Script-Vergleichs-Tupel
  (Activity, f) fand deshalb nie etwas -> "read-back is missing" auf gesundem
  Deploy. Fix: persisted()-Helfer akzeptiert Task./Event.-Materialisierung.
  Vorher-Nachweis: CI #283 Run 50488428069 Stage 3a rot bei 17/17 gruenen Tests.

## Developer 19.12. — Type-Umstellung (Decision 24809)

- **Task.Type-Picklist-Werte GEMESSEN:** `Call|Meeting|Other|Email` (alle aktiv).
  Probe-Route: deployte 62.0-Klasse `Scr542TypeProbe` (System-Kontext, umgeht den
  CLI-FLS-Blindfleck) + `sf apex run` — Klasse danach destructiv gelöscht
  (Read-back: ApexClass-Count 0). Die Werte waren der Architekt-Vorbehalt in 24809.
- **Neutral-Fixtures:** `Type='Other'` (valid, weder Call noch Email) ersetzt
  `Subject='Send Letter'`; Test-Methode `sendLetterCompleted_doesNotReset` →
  `otherCompleted_doesNotReset` (Tester-Coverage-Mapping in 24798 umschreiben).
- **runAs(closer)+Type-Insert ist haus-beweist gruen:** 413/504-Tests (c482c7e)
  inserteten `Type='Call'` in `System.runAs(closer)` — CI-gruen, released.
- **Seed-FLS-Constraint (offen fuer Tester/Architect):** `tests/e2e/scr542-seed.apex`
  laeuft anonym (`sf apex run`) als CLI-Benutzer — der nennt jetzt `Type='Call'`,
  aber Task.Type ist fuer diesen Benutzer FLS-blind (Compile-Fehler im Anonymous-
  Kontext). Seed-Ausfuehrung braucht einen Benutzer mit Task.Type-Rechten oder
  eine FLS-Freigabe (PS-Entscheidung — nicht Developer-Scoping, keine stille
  PS-Aufweitung).
- **E2E-Specs:** `SCRUM-542.spec.ts` / `_probe542.spec.ts` referenzieren Subject/Type
  nicht (grep-measured) — nur der Seed aendert sich.
