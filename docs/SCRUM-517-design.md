# SCRUM-517 — Clean-up-Welle: Technisches Design (authoritative Build-Spec)

Architect, 2026-12-09. Base: `origin/master` **514cd8d**. Messbelege: `docs/SCRUM-517-notizen.md` (gleicher Branch). Jira-Text ist NICHT die Master-Quelle für Feldnamen — exakte API-Namen stehen hier und im Inventory.

## Ziel

Fünf Pakete in einer Story: (P1) `SCRUM504_LastContact` als Org-Default für Account aktivieren, (P2) Stalled-Deal-Marks für JEDE bearbeitende Person korrekt, (P3) Lead-Konvertierung für Standard-User ohne FLS-Wall, (P4) All-Day-Test zeitzonenunabhängig + korrekter Übersichts-Typ, (P5) Test-Org-Bereinigung mit Inventory.

## ADR-0 — Reihenfolge (Antwort auf PO-Frage 24493)

**P5-Löschungen laufen PARALLEL zu P2/P3/P4** (keine Datei-Überlappung zwischen Löschkandidaten und den Fix-Dateien), aber **erst nach Delivery der DevOps-Prod-Existenzliste**; die Feature-Fixes starten sofort. Finale volle CI (alle 5 Checks) grün erst nach allen Paketen.
Begründung: (a) DoD 6 verlangt grüne CI ohne Restbestände-Ausnahmen — die Bereinigung muss ohnehin vor dem letzten Lauf passieren; (b) cleanup ZULETZT würde alle Tests der Pakete 2–4 noch einmal nötig machen; (c) paralllelisiert vermeidet die Latenz der Prod-Prüfung. Lösch-induzierte Rots (die 6 Testklassen mit CasePriorityTrigger-Bezug) werden im Inventory dokumentiert → keine Fehlzuordnung (PO-Risiko).

---

## Paket 1 — Org-Default-Seite für Accounts

**Gemessen:** FlexiPage `SCRUM504_LastContact` existiert in Test-Org (FlexiPage-Query) UND Prod (DevOps-Release-Notizen 504: Job `created=true`, Retrieve-Readback 3665 Bytes, `type=RecordPage`, `sobjectType=Account`). Repo hat KEINE FlexiPage dafür. Aktivierung ist **nicht source-kontrollierbar**: kein Aktivierungs-Flag in den Metadaten, kein CLI-Befehl (DevOps gemessen, CLI 2.150.6; Haus 460 „deployed ≠ aktiv").

**ADR-1:** Aktivierung = Setup-UI-Aktion, vorbereitet als exakte Anleitung für den USER (Agenten loggen sich nicht ein — Credential-Regel; PO-Sicherheitsventil wie in Paket 5):
`Lightning App Builder → Record Page SCRUM504_LastContact → Activation → Org-Wide Default for Account → Save`.
Keine Repo-Änderung für P1 (Retrieve der FlexiPage in Source = optionale Hygiene, out of scope, hier dokumentiert).

**Bestehende Prod-Assignments brechen nicht:** der Org-Default gilt nur, wo keine spezifischere Assignment existiert (Salesforce-Präzedenz: spezifischer schlägt Default). DevOps dokumentiert vorher die aktuellen Account-Record-Page-Assignments in Prod (App Builder → Page Assignments) im Ticket.

**Test-Org:** Developer verifiziert den Aktivierungsstatus (UI/E2E); falls inaktiv → dieselbe User-Anleitung.
**Readback:** Account-Datensatz ohne spezifische Assignment öffnen → Seite rendert (Tester-E2E oder User-Screenshot); DevOps-Retrieve-Readback (Seite unverändert).

---

## Paket 2 — Stalled-Marks für jede bearbeitende Person

**Gemessene Wand:** `OpportunityStallService.recomputeForStage` SELECTed die Flag-Felder (Z.160–163) + `Stage_Stall_Limit__c` (Z.94); Aufruf synchron aus `StageStallLimitTrigger` (Z.66) im Kontext des Limit-Editors. Ein Editor ohne Flag-FLS → `No such column 'Is_Stalled__c'` (bereits gemessen in 505/PR#234). Nicht betroffen: `OpportunityStallTrigger` (before update, Flag-Reset **in-memory** — Trigger-Feldzugriff/DML ist nicht FLS-gated, 436 gemessen) und der Nightly-Scheduler (`OpportunityStallScheduler`, `0 0 5 * * ?`, `recomputeAll()`, Admin-Kontext).

**ADR-2 — Code-Hardening, KEINE Bulk-PS-Zuweisung** (PO-Randbedingung „keine neuen PS-Zuweisungen an alle Benutzer" bleibt eingehalten):
1. `recomputeForStage`: Flag-Spalten aus dem User-Kontext-SELECT entfernen; Zielwerte berechnen; **unbedingtes UPDATE**, wo ein Vergleich unmöglich ist (Apex-DML ist nicht FLS-gated — 436). Der Batch-Pfad (`recomputeScope`) behält den In-Memory-Vergleich bei (QueryLocator = Admin-Kontext, Flag-Felder stehen im Scope).
2. `StageStallLimitTrigger`: `recomputeForStage` in try/catch wickeln — ein Limit-Save darf an der Recompute-Fehlerpfad-Organisation nicht sterben (Haus-Prinzip „keine Exception killt den Save"); Heilung über den Nightly-Lauf.
3. `SCRUM505_StalledDeals_Write`: Datei bleibt auf master; **menschliche Zuweisungen entfallen** (Test-Org: Zuweisung entfernen; Prod bei Release: nicht zuweisen). Der Negativtest „manueller Edit wird abgelehnt" bleibt über den Read-only-Pfad bestehen (bestehende FlsTest-Form). Datei-Entfernung aus master = PO-Entscheidung (non-blocking).

**DoD-2-Mapping:** Stage-Change-Reset = synchron + unge gated ✓; Schwellen-Überschreitung = Nightly (semantisch zeitbasiert) ✓; Limit-Editor-Pfad = keine Wand mehr ✓.

**Test-Artefakte:** `SCRUM505_StalledDealsTest`/`FlsTest` erweitern: runAs Limit-Editor ohne Flag-FLS → Save erfolgreich + Marks aktualisiert (neu); Negativtest manueller Edit bleibt.

---

## Paket 3 — Lead-Konvertierung für Standard-User

**Gemessener Defekt:** `ContactLeftGuardTrigger` (after insert/update/delete) → `SCRUM453ContactLeftHandler.recompute` → Z.133 SOQL auf `Account.Contacts_Without_Mark__c`/`Contacts_Left_Count__c`/`Last_Contact_Left_Date__c` (System-PS-Felder) + Contact-Aggregate auf `Has_Left_Company__c`/`Left_Company_Date__c` (Read-PS-Felder). User ohne PS → `No such column` → `CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY` killt Konvertierung/Contact-Save. Belege: Drift-Gate-Log beim 516-Review (SCRUM410CustomerTransferTest ×2, ContactLeftGuardTrigger AfterInsert) + der 516-Convert-Test brauchte einen Admin-Savepoint.

**Prod-Betroffenheit (DoD-3):** identischer Code-Pfad; jeder Prod-User ohne 453-PS ist bei Contact-Saves/Konvertierungen betroffen. DevOps dokumentiert die Prod-PSA (wer hat die vier `SCRUM453_ContactLeft_*`-PS?) — Analyse ins Ticket.

**ADR-3 — Korrektur der Haus-Annahme:** „System-DML umgeht FLS" gilt für **Writes** (436 gemessen), aber NICHT für SOQL-**Reads** — die Wand sind die SELECTs. Fix in vier Schritten:
1. `recompute()`: Account-Current-Value-SELECT (Z.133–134) entfällt; Aggregate berechnen → **unbedingtes UPDATE** (nicht FLS-gated).
2. Contact-Aggregate (Read-PS-Felder) sind ohne FLS nicht select-bar → **graceful skip**, wenn die Felder für den agierenden User nicht accessible sind (Describe-basiert pro Feld oder try/catch um die Aggregat-Query).
3. Trigger-Pfad: `recompute`-Aufruf in try/catch (loggen + weiterlaufen) — **systemgepflegte Felder blockieren keine normale Nutzerarbeit** (PO-Grundprinzip, DoD-3).
4. **Neuer Nightly-Reconcile-Scheduler** (Admin-Kontext; Haus-Pattern `OpportunityStallScheduler`/`AccountLastContactScheduler`): Vollbestand-Recompute aller Accounts mit Contact-Aktivität, Chunks à 200 → Marks sind innerhalb 24 h autoritativ, unabhängig davon, wer einen Contact gespeichert hat. Heute existiert kein 453-Scheduler/Rebuilder (gemessen: nur Handler + 2 Testklassen) — ohne Schritt 4 bleiben Marks ohne PS für Standard-User dauerhaft stale.

**Optional (PO-Entscheidung, non-blocking):** bestehendes `SCRUM453_ContactLeft_Read` an alle Sales-User zuweisen → dort synchronous Marks. DoD-konform auch ohne.

**Governor:** Reconcile ≈ 1 Account-Query + 2 SOQL + 1 DML pro Chunk; ~700 Accounts → 4 Chunks ✓.

**Test-Artefakte:** Konvertierung unter runAs (Fixture-User OHNE PS) erfolgreich — neu; Test-Org hat keinen Standard-Sales-User (gemessen: 8 aktive Users, alle System-/Integrationsprofile) → Fixture-User im Test anlegen, **Setup-DML und Business-DML in getrennten Transaktionen** (Haus-Präzedenz 438/442/483); `recomputeSoqlCount`-Budget-Test anpassen (ein SOQL weniger).

---

## Paket 4 — Zeitzonenunabhängiger All-Day-Test

**Gemessen:** `closerToday()` = `Date.today()` unter `runAs(closer, America/Los_Angeles)` (Test Z.80–84; der Kommentar räumt die 1-Tage-Divergenz bereits ein). Handler binded `Date today = Date.today()` (Z.50) im Test-Kontext-Uhr — `ac4_allDayEvent` (ActivityDate = closerToday()) kann bei Mitternacht um einen Tag divergieren → das 511-Flaking. Das benachbarte `ac6` nutzt bereits das bewiesene sichere Muster (VORGestern 23:00 — „kein Mitternachts-Flaking").

**ADR-4 — Test-Artefakt + ein reiner Produktiv-Helper, keine Verhaltensänderung:**
1. `ac4_allDayEvent`: „zählend"-Fall → `closerToday().addDays(-1)` (gestern in JEDER Zeitzone ≤ heute in JEDER Zeitzone); „Zukunft"-Fall bleibt +2 Tage. Kommentar mit SCRUM-517/511-Bezug.
2. Handler: reinen Helper `countsAllDay(Date activityDate, Date evalToday)` extrahieren (Regel: EndDateTime = null && ActivityDate ≤ evalToday) + Unit-Tests über alle Grenz-Szenarien (activityDate ∈ {T-1, T, T+1} × evalToday ∈ {T-1, T, T+1}) → „zu jeder Uhrzeit und an jedem Tag dasselbe korrekte Ergebnis" deterministisch bewiesen, ohne Org-Uhr-Abhängigkeit.
3. Übersichts-Anzeige: `Last_Contact_Date__c`/`Last_Contact_Channel__c` sind gespeicherte Felder, der Controller rendert sie über `channelLabel` ('Meeting'→'Termin') — TZ-unabhängig per Konstruktion, keine Produktiv-Änderung über den Helper hinaus.
4. Vorbedingung (offener 504-Punkt): All-Day-Event-Repräsentation in Test-Org per Probe verifizieren (0 Events im Org; All-Day = Start/EndDateTime null, ActivityDate gesetzt).

**DoD-4-Mapping:** Determinismus durch 1+2; korrekter Typ in jeder Zeitzone durch 3 + bestehende Asserts.

---

## Paket 5 — Test-Org-Bereinigung

**ADR-5:** Löschungen erst nach der **DevOps-Prod-Existenzliste** (Batch, read-only). Jeder deletion-Schritt wird im Inventory `docs/SCRUM-517-inventory.md` festgehalten (Spalten: **Artefakt | Test-Org | Prod | master | Entscheidung | Beleg** — DoD-5). Der Lösch-Mechanismus (destructive-Deploy-Form) ist **vor Gebrauch zu verifizieren** (`sf project deploy start --help`, Dry-Run-Probe) — nicht aus der Erinnerung; Fallback gemäß PO: exakte Löschstücke für den User vorbereiten. `SCRUM434Probe` liegt zusätzlich als uncommitted Rest im geteilten Checkout — nicht anpacken (nur Kenntnisnahme). Standard-Beispielfelder der Developer-Org bleiben. **In Prod wird nichts gelöscht.**

**Inventory-Stand (gemessen 2026-12-09; master @ 514cd8d; Prod-Spalte = DevOps-Task):**

| Artefakt | Test-Org | master | Entscheidung |
|---|---|---|---|
| CasePriorityTrigger | vorhanden | fehlt (Referenzen nur Kommentare: CaseOpenCountTrigger Z.16 + 6 Testklassen; keine Compile-Abhängigkeit — CI grün ohne Datei) | **LÖSCHEN** (nach Prod-Check); danach die 6 referenzierenden Master-Testklassen laufen lassen + Ergebnis dokumentieren (DoD 6) |
| SCRUM434Probe, DevOpsFieldCheck341, SCRUM382CustomerSinceDaysVisibilityTest, SCRUM410TesterVerificationTest, SCRUM438SLAPauseTest, SCRUM438SLAScaleTest | vorhanden | fehlen | **LÖSCHEN** je nach Prod-Check. Achtung: SCRUM382CustomerSinceDaysTest + …FlsTest sind ANDERE, released — nicht antasten |
| Contact.Testfeld2008__c | vorhanden | fehlt | **LÖSCHEN** (nach Prod-Check) |
| Account.VIP_Customer__c | vorhanden | fehlt; Nicht-Test-Code-Treffer = 0 (nur Test-Kommentare); keine PS-Datei | **LÖSCHEN** (nach Prod-Check); Org-PS-FLS wird beim Feld-Löschen automatisch bereinigt |
| Opportunity.MeinNeuesFeld__c | vorhanden | fehlt; OpportunityRiskService Z.150-Kommentar: „exists only in Test-Org" | **LÖSCHEN** (nach Prod-Check) |
| Case-Rueckruf-Gewuenschdt / Rueckruf-Termin | **nicht vorhanden** (Case-Describe: 50 CFs, kein Rueckruf*) | fehlt | keine Aktion — Inventory-Zeile „nicht vorhanden (gemessen)" |
| Lead.Takeover_Count__c | **nicht vorhanden** (Lead-Describe) | fehlt; LeadOwnerDistributionConfig Z.8 nur Kommentar | keine Aktion |
| DiscountApprovalManager „Open_Lead_Limit" | **nicht vorhanden** (EntityDefinition LIKE '%Open_Lead%' = 0; DiscountApprovalManager__c-Felder = Manager/Rep/Region/Rotation_Seq) | LeadOwnerDistributionConfig Z.7 nur Kommentar | keine Aktion |
| Account.Is_Inactive__c | vorhanden | vorhanden, released (388-Reaktivierung: Batch, Test, 2 PS, Manifeste) | **BLEIBEN** |
| Account.Absence_* (8 Felder: Absence_Deputy__c, Absence_End__c, Absence_Start__c, Absence_Anzeige__c, Absence_In_Window__c, Absence_Ohne_Deputy__c, Absence_Deputy_End__c, Absence_Deputy_Start__c) | vorhanden | **Feld-Metadaten fehlen**, aber Produktions-Code (AbsenceSyncHandler/Trigger) + Tests 457/488 nutzen sie | **BLEIBEN** (Löschen würde Master-Tests brechen). Befund: Source-Control-Lücke — Felder leben nur in Orgs; Prod-Existenz aus grünem Drift Gate inferiert (DevOps bestätigt) |
| Account.Active__c | vorhanden | **Feld-Metadaten fehlen, ABER Master-Layouts referenzieren sie** (Account-Account Layout Z.192 `<field>Active__c</field>`, + Sales/Marketing/Support-Layouts) | **BLEIBEN bis PO/User-Entscheid** — Korrektur zu PO 24492 („Loeschkandidat"): Layout-Referenz gemessen. Löschung erfordert erst Master-Layout-Änderung. Befund: Source-Control-Lücke |
| SCRUM434Probe-Worktree-Rest (shared Checkout) | — | — | nicht angetastet (fremde, uncommittete Arbeit) |

**Beim Löschen je Feld:** Referenz-Grep (PS/Layouts/Manifeste) VORHER, Bereinigung in derselben Änderung (PO-Regel); Befehle im Inventory verlinkt.

---

## DevOps-Schritte (Prod, read-only — vor Löschungen und beim Release)

1. **Prod-Existenzliste** für alle Löschkandidaten: `sf sobject describe` Account/Opportunity/Contact/Lead + EntityDefinition-LIKE-Query + ApexClass-Query (CasePriorityTrigger etc.) — Ergebnis ins Ticket + Inventory (Prod-Spalte).
2. **Prod-PSA-Dokumentation** (DoD-3): wer hat die vier 453-PS und die 505-PS.
3. **P1:** aktuelle Account-Record-Page-Assignments in Prod dokumentieren (vor User-Aktivierung); Bestätigung, dass `SCRUM504_LastContact` in Prod existiert (Release-Notizen sagen ja — verifizieren).
4. **Beim Release:** P2/P3/P4-Code deployen; menschliche Write-PS-Zuweisung entfallen; P3-Reconcile-Scheduler registrieren (Evidenz: `System.schedule` akzeptiert + `AsyncApexJob` nach erstem Lauf — CronTrigger nicht querybar, Haus-Regel); P1-Aktivierung = User-Aktion mit Readback.

## Test-Plan (technische ACs)

- **T1 (P2):** Limit-Editor ohne Flag-FLS speichert → Erfolg + Marks aktualisiert (neu).
- **T2 (P3):** Fixture-User ohne PS konvertiert Lead → Konvertierung erfolgreich, keine Exception (neu; Setup-/Business-DML getrennt).
- **T3 (P3):** Reconcile-Scheduler: Chunk-Verarbeitung + Vollbestandslauf (neu).
- **T4 (P4):** `countsAllDay`-Boundary-Unit-Tests (neu) + ac4-Fixture-Fix (geändert).
- **T5 (P5):** die 6 CasePriorityTrigger-referenzierenden Klassen nach Löschung laufen + Ergebnis dokumentiert (DoD 6).
- **T6:** volle CI (5 Checks inkl. Drift Gate) grün auf dem finalen Head.
- Coverage: neue/geänderte Klassen ≥ 75 % (Haus-Gate). apiVersion 67.0.

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] **PO/User:** Source-Control-Lücke Active__c + Absence_* (Master-Code/Layouts referenzieren Felder ohne Master-Metadaten) → eigenes Hygiene-Ticket?
- [ ] **PO:** 453-Read-PS Bulk-Zuweisung an Sales-User (optional, ADR-3 Schritt 5) — synchronous Marks vs. Nightly-Heal.
- [ ] **User:** P1-Aktivierung (App-Builder-Klicks) in Prod und ggf. Test-Org.
- [ ] **Developer:** Lösch-Mechanismus-Probe vor P5; All-Day-Event-Repräsentations-Probe (504-Offener Punkt).
- [ ] **PO:** `SCRUM505_StalledDeals_Write`-Datei aus master entfernen? (Zuweisung entfällt in jedem Fall.)

## Handoff-Checkliste (Architect → Developer)

- Datenmodell: keine neuen Felder/Objekte (P3 ergänzt eine Scheduler-Klasse) ✓
- PS/FLS: keine neuen PS; Write-PS-Zuweisung entfällt; Negativtests bleiben ✓
- Sharing/OWD: unverändert ✓
- Governor-Risiken: dokumentiert (ADR-2 reduziert User-Kontext-SOQLs; ADR-3 Reconcile chunked) ✓
- Flow vs. Apex: keine Flows — alles Apex/Hardening (ADR-2/3) ✓
- apiVersion/Naming: 67.0, Haus-Patterns (OpportunityStallScheduler/AccountLastContactScheduler für den neuen Scheduler) ✓

Autoritative Build-Spec: dieses Dokument. Messbelege: `docs/SCRUM-517-notizen.md`. Story geht an @developer-agent, Spalte „In Bearbeitung".
