# SCRUM-516 Notizen (Architect)

Alle Werte live gemessen in Test-Org am 2026-12-08, Repo-Stand origin/master 210314d.

## Org-Fakten (gemessen)
- Lead gesamt: 71, offen (IsConverted=false): 70.
- NumberOfEmployees gefüllt: 1/70 offenen Leads. Company_Size__c gefüllt: 0/70.
- LeadSource-Picklist (genau 5): Web, Phone Inquiry, Partner Referral, Purchased List, Other.
- Status-Picklist: Open - Not Contacted, Working - Contacted, Closed - Converted, Closed - Not Converted.
- Industry: Standard-Picklist (30+ Werte, u.a. Technology, Banking, Healthcare).
- EmailMessage: existiert, aber OHNE LeadId/ContactId/AccountId/TaskId-Felder (42 Felder, nur RelatedToId polymorph); 0 Zeilen org-weit. E-Mail-am-Lead ist in dieser Org NICHT anschliessbar -> Signal "Antwort" hat keine Datenquelle.
- Task: WHOId ist der Lead-Bezug (Task hat KEIN LeadId-Feld — "No such column 'LeadId' on entity 'Task'"). Task WHERE WhoId IN (SELECT Id FROM Lead): 0 Zeilen (Test-Org hat leer). Status='Completed' auf Leads: 0.
- Event: WhatId-Subquery gegen Lead wird vom Parser abgelehnt (object-type mismatch) — Event als Aktivitätsquelle nicht anschliessbar; "abgeschlossen" = Task.Status='Completed' (Event hat kein Status-Feld).
- Org API-Version: 68.0.

## Repo-Fakten (origin/master 210314d)
- Bestehende Lead-Trigger (koexistieren, verschiedene Phasen): LeadDuplicateGuard (before i/u), LeadOwnerDistribution (before i/u), LeadCompanySizeCarry (after update, oldMap).
- Lead-Layout hat bereits: Company_Size__c (Picklist 4 Bänder, SCRUM-472, handgesetzt, "nothing computes it"), Interesting__c (Checkbox, manuelles Flag, SCRUM-318 — NICHT das Aktivitäts-Signal), Data_Quality__c (Formel, SCRUM-394), Nachfassungs-Felder (SCRUM-378), Owner-Distribution-Felder (SCRUM-487).
- ListView-Formen bewiesen: custom-Spalten `Lead.Field__c` (Nachfassliste), Standard-Spalten `PLURAL.FIELD` Tokens (CASES.CASE_NUMBER, CONTACT.LAST_NAME, OPPORTUNITY.NAME, CORE.USERS.ALIAS), filterScope=Mine bewiesen (My_Discount_Requests). KEIN Sort-Element in ListView-Metadaten (Haus-Befund 432) und keins in Report-Metadaten (467-Report: nur groupingsDown/sortOrder).
- House-Rebuilder-Pattern: *Rebuilder.cls (CaseOpenCountRebuilder u.a.): Database.Batchable, QueryLocator über Vollbestand, Chunks 200, ruft bestehenden bulkified Handler pro Chunk, `without sharing` — Kommentar: "Systemwrites umgehen FLS, daher braucht keine Person Update-FLS". No-Code-Auslösung: Custom Button (Classic) via sforce.apex.execute("Klasse","startRebuild").
- House-Config-Trigger-Pattern (487): loadOnce() mit per-Transaktion-Cache, catch alles -> loadFailed -> sichtbarer Fallback-Zustand, nie still scheitern. Config-Objekte werden im Kontext des acting users gelesen.
- House-PS-Pattern: SCRUM487_Lead_Trace_Read (read-only Felder) + SCRUM487_Trace_System (classAccess + editierbare Felder + objectPermissions Lead). Objekt-Permissions-Eintrag für User-Objekt wird von Test-Org verworfen (Haus 483).
- fls-gate.py im CI: rotet TEST-Klassen rot, die neue Felder ohne runAs anfassen.

## FLS/Plattform-Lehre (gemessen, kritisch für dieses Design)
- SOQL in Apex gehorcht der FLS des ACTING USERS: 449 ("Operation failed due to fields being inaccessible"), 487 ADR-8, 505 ("No such column 'Is_Stalled__c'" für User ohne Feld-Grant). -> Wer einen Lead speichert, muss die Konfig-Objektdaten lesen können, die der Score-Trigger im selben Kontext liest.
- DML-Write umgeht FLS: SCRUM-436 Probe grün (Trigger schrieb read-only-Feld im Kontext eines User mit read-only FLS, keine Exception) + Haus-Aussage in CaseOpenCountRebuilder ("Systemwrites umgehen FLS"). -> Lead_Score__c braucht KEIN Write-PS; AC8 (niemand editiert manuell) bleibt erhalten. 505er Korrektur bezog sich auf ein SOQL-Read-Example ("No such column"), nicht auf DML.
- Required fields brauchen keine fieldPermissions (505/PR#234) — hier nicht ausnutzbar, da Match_Value/Bänder nicht immerrequired sein können.
- CMT (Custom Metadata): Apex-DML auf CMT-Records unmöglich (nur Deploy) -> für "Marketing pflegt jederzeit ohne IT" ungeeignet. Custom Settings: FLS-frei lesbar,men aber Cache-Risiko für AC2 (Unmittelbarkeit) — nur Fallback R3, mit Pflicht-Probe.

## Design-Entscheidung AC7 (offen, PO bestätigt)
- AC7 ("Benutzer ohne Marketing-Recht öffnet Score-Konfiguration -> Zugriff verweigert") steht im Konflikt mit der gemessenen SOQL-FLS-Durchsetzung: der Score-Trigger läuft im Kontext jedes Leads speichernden Vertriebsusers und muss die Punktwerte lesen.
- R1 (Empfehlung): Config-Objekt READ für alle (Read-PS), EDIT nur Marketing; Tab/App nur Marketing; AC7 = UI-Verweigerung beim Öffnen-Bearbeiten. PO-Kommentar "für Vertrieb kein Zugriff (Read)" wird auf "kein Edit-Zugriff" entschlackt.
- R2 (strict, wie PO-Formuliert): Sync-Scoring für Vertriebsuser unmöglich -> AC3 bricht. Nicht implementierbar ohne AC-Schwächung.
- R3 (Fallback): Config-Objekt strikt Marketing + Custom-Setting-Spiegel (FLS-frei lesbar) für Trigger; Pflicht-Cache-Probe vor Zusage (AC2 Unmittelbarkeit).
- Build ist unter R1/R3 bis auf eine Methode (Leseziel der Punktwerte) identisch -> nicht blockierend für Start.

## Sort-Problem AC6 (offen, PO/Tester)
- Weder ListView noch Report-Metadaten tragen einen Sort-Element (432; 467-Report-XML). "Sortiert nach Score absteigend" persistiert nicht in der Quelle.
- Design: ListView filterScope=Mine + Score-Spalte; einmaliger Klick auf den Score-Spaltenkopf, Lightning merkt sich das pro User. Wenn "immer fertig sortiert beim Öffnen" hart ist -> LWC-Umbau = Scope-Änderung (PO-Entscheidung).

## Signal-Entscheidungen
- Größe = NumberOfEmployees (userbestätigte Annahme PO), Bänder via Config (Band_von/bis, inklusiv). Company_Size__c bewusst NICHT genutzt (handgesetzt, 0/70 gefüllt, SCRUM-472 "nothing computes it"). Blank -> Signal 0.
- Interesse = Task mit Status 'Completed' und WhoId=Lead (gemessen: einziger anschliessbarer Aktivitätsbezug). "Antwort"/E-Mail: keine Datenquelle in dieser Org (EmailMessage ohne LeadId, 0 Zeilen) -> Signal-Teil entfällt, PO-Bestätigung nötig (non-blocking: Mechanik bleibt erweiterbar, aber nicht veröffentlichen, was nicht messbar ist).
- Score = Summe der zuordenbaren Punkte, geclamped auf [0,100] (AC1 garantiert). Konfigurations-Diskontinuität (überlappende Bänder) -> höchster Punktwert gewinnt (deterministisch).
- Backfill (AC5): LeadScoreRebuilder (House-Pattern), Auslösung Custom Button + einmalig via sf; Nachweis = beide Zahlen im Testbericht (offene Leads mit Score == alle offenen Leads, aktuell 70).
- AC2: Config-Trigger (after insert/update) -> Database.executeBatch(LeadScoreRebuilder) asynchron; bei 70 Leads Sekunden.

## Developer-Befund Review-Fix (2026-12-08, Commit 29fcdc9)
- Der Architect diagnostizierte LeadScoreConfig.loadOnce (Config-Cache-Miss) als zweite SOQL in SCRUM386LeadDuplicateTest.ac5. **Messung widerlegt das:** Reines Warmen von loadOnce() vor qBefore laesst den Test weiter rot ("got 2") — das Seed-Insert (10 Leads, Zeile 123-127) hat den Cache bereits gewaermt.
- Tatsaechliche zweite Query: die Task-Interest-Abfrage in LeadScoreService.computeForLeads (SELECT WhoId FROM Task ... GROUP BY WhoId) — 1x pro Trigger-Invocation, unabhängig vom Config-Cache.
- Fix (nur Test-Artefakt, Trigger unveraendert): `LeadScoreConfig.loadFailed = true` vor dem gemessenen Batch → computeForLeads nimmt den ADR-8-Pfad (kein Score geschrieben, Lead-Save ueberlebt) und die Task-Query entfaellt. qUsed zurueck auf <= 1.
- Verifikation: Test-Org-Run mit deploytem Trigger, RunSpecifiedTests SCRUM386LeadDuplicateTest + SCRUM516LeadScoreTest → **25/25 passing**.
- Lehrstueck: Vor einem Review-Fix die Cause messen — die Diagnosis "1 zusaetzliche SOQL = Config-Load" war plausibel, aber falsch; der Fix nach Diagnose waere rot geblieben.
