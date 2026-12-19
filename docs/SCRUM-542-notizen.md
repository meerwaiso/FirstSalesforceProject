# SCRUM-542 — Notizen (Architect)

Basis: origin/master @ c482c7e ([SCRUM-541] ... #279), Worktree `worktrees/SCRUM-542`,
Branch `feature/SCRUM-542-missed-call-streak`. Org-Probes: Test-Org, read-only, 2026-12-19.

## Befund-Log (alles gemessen, mit Probe-Route)

- **Task.Type existiert nicht mehr in Test-Org (API 68.0)** — drei unabhängige Wege:
  1. `Schema.getGlobalDescribe().get('Task')...fields.getMap().containsKey('Type')` → **false** (userungefiltert, `sf apex run`)
  2. SOQL `SELECT Type FROM Task` → `Invalid field` (`sf data query`) bzw. `No such column` (`sf apex run`)
  3. `new Task(Type='Call', ...)` → Compile-Fehler (`sf apex run`)
  `Schema.sObjectType.Task.fields.getMap()` (User-Kontext) ebenfalls false.
- **Master kompiliert deshalb nicht mehr gegen Test-Org:** `LastRealContactDateTrigger.trigger/.cls`,
  `AccountLastContactHandler.cls` (countsTask), `SCRUM413LastRealContactDateTest.cls`,
  `SCRUM504LastContactTest.cls` referenzieren `Type`. PR #279 (19.12.) CI grün trotzdem:
  Apex-Job testet deployten Org-Code, nicht Branch-Code (Haus 438/517); Drift Gate für #279 = **skipped**.
  → Eigenes Bug-Ticket nötig (User/PO-Entscheidung), NICHT in SCRUM-542-Scope.
- **Ersetzbare Felder (gemessen via `sf sobject describe Task`, 39 Felder):**
  - `Subject`: Combobox-Picklist [Call, Email, Send Letter, Send Quote, Other] → **Rep-Sichtbarer Kanalfeld-Weg**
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