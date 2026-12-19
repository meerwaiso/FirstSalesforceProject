# SCRUM-542 — Design: „Try another channel" nach 3 verpassten Anrufen in Folge

Author: architect-agent · 2026-12-19 · Branch: `feature/SCRUM-542-missed-call-streak` ·
Basis: `origin/master` @ `c482c7e` ([SCRUM-541] … #279) · Alle Org-Messwerte 2026-12-19
(Test-Org, read-only). Messwerte-Flash: `docs/SCRUM-542-notizen.md`.

Diese Datei ist die **authoritative Build-Spec**. Exakte Namen und XML stehen HIER —
nie Namen aus dem Jira-Kommentar kopieren (Jira-Converter verunstaltet `__c` und XML;
House-Befund SCRUM-375/432/515).

## Ziel

Ein Kontakt, bei dem ein Rep **drei verpasste Anrufe in Folge** logged, wird markiert
(`Try_Another_Channel__c`) mit Zähler und Datum des letzten Versuchs; ein Rep-List-View
zeigt genau diese Kontakte. Jeder erreichte Kontakt (abgeschlossener Call, E-Mail-Aktivität,
abschließender Termin) setzt den Zähler auf 0 und hebt die Markierung. Gelöschte Anruf-
Tasks dürfen nicht zählen; Alt-Daten werden nicht nachträglich gezählt.

## Measured Baseline (2026-12-19, Test-Org, read-only)

| Messung | Wert | Quelle |
|---|---|---|
| `Task.Type` | **existiert** — Picklist `Call, Meeting, Other, Email` (alle aktiv). Die ursprüngliche Messung „existiert nicht mehr" war ein **FLS-Blindfleck**: Describe/SOQL/anonymes Apex liefen als CLI-Benutzer ohne Feldrechte. Korrigiert 19.12. via Tooling-FieldDefinition (`Type \| Picklist`) + deployter 62.0-Klasse (System-Kontext) | Tooling-API + `Scr542TypeProbe` (19.12.) |
| `Task.Subject` | Picklist/Combobox, Werte: `Call, Email, Send Letter, Send Quote, Other` | `sf sobject describe Task` |
| `Task.Status` | Picklist: `Not Started, In Progress, Completed, Waiting on someone else, Deferred` | dito |
| `Task.TaskSubtype` | Picklist: `Task, Email, ListEmail, Cadence, Call, LinkedIn` (systemverwaltet, EAC/LinkedIn) | dito |
| `Task.CallDisposition` | String, **keine** Picklist-Werte (freitext, nicht als Signal nutzbar) | dito |
| Datenlage | Contact **694**, Task **1** (System-Kampagnen-Task, WhoId=null), EmailMessage **0**, Event **0** | `sf data query` COUNT/GROUP |
| Haus-Muster | 413 (`LastRealContactDateTrigger`: Contact-Level-Task-Trigger, WhoId, dünner Dispatcher + Handler), 504 (Account-Rollup, Event-End-Regel), 541/515 (List-View-Shapes), 403/413 (FLS read-only PS + Trigger-Write) | `origin/master` @ c482c7e |
| List-View-Filter-Shape | `<filters><field>BARE_API_NAME</field><operation>equals</operation><value>…</value></filters>` (Kritische_Kontakte, master) | `git show origin/master:…Kritische_Kontakte…` |
| Kontakt-Layout | `force-app/main/default/layouts/Contact-Contact Layout.layout-meta.xml` (flaches layouts/-Verzeichnis) | `git ls-tree origin/master` |
| `objects/Task/` im Repo | existiert **nicht** → Developer legt `objects/Task/fields/` an (Standard-Object-Feld-Pattern, Skill `salesforce-sf-deploy-standard-object-fields`) | `git ls-tree origin/master` |

## Befund (KRITISCH,跨-Ticket) — **ZURÜCKGENOMMEN 19.12. (Fehldiagnose)**

**Ursprüngliche (falsche) These:** „`Task.Type` ist aus dem Test-Org-Wörterbuch entfernt; master kann nicht mehr kompilieren."
**Korrigiert:** `Task.Type` **existiert** als Picklist (`Call/Meeting/Other/Email`, gemessen 19.12. via
Tooling-FieldDefinition und deployter 62.0-Klasse). Die drei damaligen Probe-Wege (Describe, SOQL,
anonymes Apex) liefen alle als CLI-Benutzer und teilen dessen **fehlende Feldrechte auf Task.Type**
(FLS-Blindfleck) — deployte Klassen und Tests erzwingen keine User-FLS, deshalb kompilierte master
und der Drift Gate #279 war gegen Prod grün.
**Konsequenz:** 413/504 bleiben auf `Type` (rückwärts konsequent — SCRUM-543/PR #282 wurde als
Fehldiagnose geschlossen, Jira 24807). SCRUM-542 nutzt ebenfalls `Type` als Anruf-Identität
(ADR-2, Decision 24809). Die Typ-Werte für Test-Fixtures (`Call`, `Email`) sind messbelegt.

## Komponenten

| # | Artefakt | Typ | Pfad | AC |
|---|---|---|---|---|
| 1 | `Missed_Call_Streak__c` | Number(3,0), default 0 | `objects/Contact/fields/Missed_Call_Streak__c.field-meta.xml` | AC1–AC4 |
| 2 | `Last_Missed_Call_Date__c` | Date | `objects/Contact/fields/Last_Missed_Call_Date__c.field-meta.xml` | AC2, AC5 |
| 3 | `Try_Another_Channel__c` | Checkbox, default false | `objects/Contact/fields/Try_Another_Channel__c.field-meta.xml` | AC2–AC5 |
| 4 | `Missed_Call_Counted__c` (Task-Marker, intern) | Checkbox, default false | `objects/Task/fields/Missed_Call_Counted__c.field-meta.xml` | AC6 |
| 5 | `MissedCallStreakTrigger` | Trigger (Task) | `triggers/MissedCallStreakTrigger.trigger` (+meta) | AC1–AC4, AC6 |
| 6 | `MissedCallStreakEventTrigger` | Trigger (Event) | `triggers/MissedCallStreakEventTrigger.trigger` (+meta) | AC4 |
| 7 | `MissedCallStreakHandler` | Apex-Klasse | `classes/MissedCallStreakHandler.cls` (+meta) | alle |
| 8 | PS `SCRUM542_MissedCallStreak` | Permission Set | `permissionsets/SCRUM542_MissedCallStreak.permissionset-meta.xml` | AC8 |
| 9 | List View `Try_Another_Channel` | ListView | `objects/Contact/listViews/Try_Another_Channel.listView-meta.xml` | AC5 |
| 10 | Layout-Integration | Classic-Layout | `layouts/Contact-Contact Layout.layout-meta.xml` (+3 Feldzeilen) | AC8 |
| 11 | Deploy-Manifeste | Manifest | `manifest/scr542-phase1-fields.xml` (Felder), `scr542-phase2-automation.xml` (Trigger+Klasse+PS), `scr542-phase3-listview-layout.xml` (ListView+Layout), je `<version>67.0</version>` (House-Shape 541) | Deploy |
| 12 | Tests | Apex | `classes/SCRUM542MissedCallStreakTest.cls`, `classes/SCRUM542MissedCallStreakFlsTest.cls` (+meta) | AC1–AC8 |
| 13 | E2E-Spec (Tester) | Playwright | `tests/e2e/SCRUM-542-try-another-channel.spec.ts` | AC5, AC8 UI |

**Nichts sonst.** Keine Validierungsregel, kein Flow, kein Report, keine Profil-Änderung,
keine OWD-/Sharing-Änderung.

## Interface / Data Structure

### Feld-XML (House-Shape; Labels dsch)

```xml
<!-- Missed_Call_Streak__c -->
<fullName>Missed_Call_Streak__c</fullName>
<label>Verpasste Anrufe in Folge</label>
<type>Number</type><precision>3</precision><scale>0</scale>
<defaultValue>0</defaultValue><required>false</required><unique>false</unique>
<!-- Last_Missed_Call_Date__c -->
<fullName>Last_Missed_Call_Date__c</fullName>
<label>Letzter verpasster Anrufversuch</label>
<type>Date</type><required>false</required>
<!-- Try_Another_Channel__c -->
<fullName>Try_Another_Channel__c</fullName>
<label>Anderen Kanal versuchen</label>
<type>Checkbox</type><defaultValue>false</defaultValue>
<!-- Missed_Call_Counted__c (Task) -->
<fullName>Missed_Call_Counted__c</fullName>
<label>Zählt zum Anruf-Streak (System)</label>
<type>Checkbox</type><defaultValue>false</defaultValue>
```

`<description>` je Feld: wer schreibt (nur `MissedCallStreakHandler`), wann Was,
dass `Missed_Call_Counted__c` intern/automatisch ist (kein Layout, keine FLS für Nutzer).

### Trigger-Prädikate (exakt — Developer kopiert 1:1)

```
ContactLink(t)   := t.WhoId != null && String.valueOf(t.WhoId).startsWith('003')   // Haus 413
DateSet(t)       := t.ActivityDate != null
MissedCall(t)    := ContactLink(t) && DateSet(t) && t.Type == 'Call'
                    && t.Status != 'Completed' && t.ActivityDate <= Date.today()
ReachedCall(t)   := ContactLink(t) && DateSet(t) && t.Type == 'Call'
                    && t.Status == 'Completed'
EmailContact(t)  := ContactLink(t) && DateSet(t) && t.Type == 'Email'
                    && t.Status == 'Completed'
MeetingEnds(e)   := e.WhoId != null && 003-Prefix && (e.EndDateTime != null ? e.EndDateTime <= Now()
                    : (e.AllDayEvent && e.ActivityDate != null && e.ActivityDate <= Date.today()))  // Haus 504-Ende-Regel
```

### Handler-Verhalten (pro Trigger-Durchlauf, bulk-safe, ein Aufruf — Haus 413)

- **Task after insert:** `MissedCall(t)` → Kontakt-Streak +1, `Last_Missed_Call_Date__c`
  = `t.ActivityDate`, `t.Missed_Call_Counted__c = true` (ein gebindelter Task-Update-DML),
  und wenn Streak ≥ 3 → `Try_Another_Channel__c = true`.
  `ReachedCall(t) || EmailContact(t)` → Reset (Streak 0, Datum null, Marker false).
  Sonst ignorieren.
- **Task after update:** nur (a) Übergang **in** `ReachedCall || EmailContact` (new qualifies,
  old nicht) → Reset; alte UND neue WhoId behandeln (Haus-504-Superset). (b) `Missed_Call_Counted__c`
  änderung durch den Handler selbst → ignoriert (Prädikat-Change-Detection, kein Static nötig).
  **Kein Increment im Update-Zweig** → das ist die strukturelle No-Retroactive-Garantie (AC7).
- **Task after delete:** `old.Missed_Call_Counted__c == true` → Streak = max(0, Streak−1);
  wenn Streak < 3 → Marker false. **After-undelete: kein Zweig** — ein gelöschter und
  wiederhergestellter Anruf zählt **nicht** erneut (sichere Richtung: zu wenig zählen
  statt Übertag-Markierung; offener Punkt OP-3).
- **Event after insert/update:** `MeetingEnds(e)` → Reset. Delete/Update-Wegfall: **kein
  Rückgängig-Machen eines bereits ausgeführten Resets** (das Treffen hat stattgefunden;
  Reset ist monoton).
- **mustWrite-Guard** (Haus 413): Kontakt-Update nur wenn sich mindestens eines der
  drei Felder ändert. Governor: ≤ 2 SOQL + 2 DML pro Durchlauf, **kein SOQL in Loops**.
- **Reset-Menge bewusst eng:** `Send Letter`, `Send Quote`, `Other` resetten **nicht**
  (ausgehende Aktivität, kein Nachweis „Person erreicht"); `EmailMessage` (echte
  Eingangs-Mail) ist in v1 außerhalb (0 Zeilen in Test-Org; Task-`Email` deckt geloggten
  Kontakt) — offener Punkt OP-2.

### List View (exakter Zielstand, Shapes gemessen: Kritische_Kontakte + AllContacts)

```xml
<?xml version="1.0" encoding="UTF-8"?>
<ListView xmlns="http://soap.sforce.com/2006/04/metadata">
    <columns>CONTACT.LAST_NAME</columns>
    <columns>CONTACT.FIRST_NAME</columns>
    <columns>ACCOUNT.NAME</columns>
    <columns>CONTACT.EMAIL</columns>
    <columns>Contact.Missed_Call_Streak__c</columns>
    <columns>Contact.Last_Missed_Call_Date__c</columns>
    <filters>
        <field>Try_Another_Channel__c</field>
        <operation>equals</operation>
        <value>true</value>
    </filters>
    <fullName>Try_Another_Channel</fullName>
    <filterScope>Everything</filterScope>
    <label>Wechsle den Kanal (542)</label>
</ListView>
```

Checkbox-Filterwert `true` (Boolean-Operation `equals`); falls die Org den Wert als
String erwartet, diff gegen den deploy-Report — Filter-Shape steht 1:1 in
Kritische_Kontakte (master), nur der Feldtyp unterscheidet sich. Spalten-Tokens:
die ersten vier existieren bereits in AllContacts (master, deployt); die zwei
Custom-Spalten folgen der 515/541-Shape (`Contact Feld__c`). **AC5 verlangt nur den
Filter** — fällt eine Spalte beim Deploy durch, ist sie Weg-Parameter, kein AC-Verstoß.

### Permission Set — `SCRUM542_MissedCallStreak` (Shape: `SCRUM413_LastRealContactDate`, master)

```xml
<fieldPermissions>  <!-- je 1 Eintrag, KEIN Profil-Edit (Haus-Regel) -->
  <field>Contact.Missed_Call_Streak__c</field>      <readable>true</readable> <editable>false</editable>
  <field>Contact.Last_Missed_Call_Date__c</field>   <readable>true</readable> <editable>false</editable>
  <field>Contact.Try_Another_Channel__c</field>     <readable>true</readable> <editable>false</editable>
</fieldPermissions>
```

`objectPermissions` Contact read = **nur übernehmen, wenn 413/504-PS es so machen**
(Shape vor Bilden gegen master diffen). **Task-Marker bekommt KEINE FLS** (intern;
Trigger liest/schreibt nur `Trigger.old/new` im Speicher, kein SOQL auf den Marker).

**AC8 „reps cannot edit by hand" wird durch `editable=false` erfüllt** (UI bietet kein
Editieren). Das Trigger-Write unter `editable=false` ist in dieser Org empirisch
belegt (403/413 ADR-5: „read-only-FLS und Trigger-Write funktioniert"). Die 505-
Korrektur (Write läuft im FLS-Modus des agierenden Users) trifft den Fall „Feld
**niemandem** granted" (Read fehlt → `No such column`) — hier hat der Rep Read über
die PS. **Verifikations-Gate für den Developer:** die 413-FlsTest-Shape
(`SCRUM413LastRealContactDateFlsTest`, master) nachbauen: (a) ohne PS: Felder nicht
lesbar (Negativ, falsifizierbar — `WITH USER_MODE`), (b) mit PS: lesbar,
Update-Versuch wirft FLS-Fehler, (c) **Trigger-Write unter Read-only-PS succeeds**
(Task-Insert durch runAs-Nutzer ohne Edit-Recht → Kontakt-Felder gesetzt). Fällt
(c) rot heraus: **STOPP und Ticket-Kommentar** — nicht stillschweigend Edit-Recht
verleihen (das würde AC8 brechen).

**PS-Zuweisung ist Teil des Handoffs** (6-fach gemessen: 382/386/388/390/398/421):
deployen ** UND** zuweisen (CLI-Target-User + menschlicher Test-Account), Read-back
aus `PermissionSetAssignment` + ein Feld über eine echte Session lesen, beides in
den Developer-Handoff-Kommentar.

### Layout

`layouts/Contact-Contact Layout.layout-meta.xml`: die drei Contact-Felder in einen
bestehenden Block (House: an 413-Feldern orientieren) einfügen — **Classic only**;
Lightning-Layouts liegen in der Org (House-Befund: repo tracked nur Classic).
Light-Sichtbarkeit = FLS (PS) + App-Builder-Platzierung = **Org-Step** (Tabelle unten).

## Architektur-Entscheidungen (ADR)

1. **Apex, kein Flow** (Default-Regel): verzweigtes Ereignis-Mapping (Insert/Update/
   Delete × Call/Email/Event), Bulk-Verhalten und Lösch-Rollback — Flows haben hier
   wiederholt Deploy-/Schema-Probleme gemacht; Haus-Muster 413/504 ist Apex.
2. **Anruf-Identität = `Task.Type == 'Call'`** (korrigiert 19.12., Decision 24809: `Type` ist
   Picklist `Call/Meeting/Other/Email` — messbelegt via Tooling-FieldDefinition + deployter
   62.0-Klasse; die frühere Annahme „`Type` existiert nicht mehr" war ein FLS-Blindfleck des
   CLI-Benutzers. `Subject` ist in Prod **Freitext** und damit als Prädikat unzuverlässig;
   `TaskSubtype`/`CallType` sind systemverwaltet/EAC, `CallDisposition` freitext ohne Werte).
   Kontakt-Bezug über **WhoId** (Haus 413; 504 nutzt WhatId→Account,
   für Kontakt ist WhoId der Haus-Weg), `ActivityDate` Pflicht (Haus 504).
3. **Outcome-Regel ohne neues Erfassfeld:** `Status='Completed'` = erreicht (Haus-
   Semantik 413/504 „abgeschlossener Call" = realer Kontakt); unvollständig +
   `ActivityDate ≤ heute` beim **Insert** = verpasst. Zukunftsdatierte Tasks sind
   geplante Anrufe und zählen nicht (sie werden später explizit completed oder
   erneut geloggt). **Rest-Unschärfe → OP-1** (Betriebsregel für Reps, PO bestätigt).
4. **Reset-Menge:** abgeschlossener Call-Task, abgeschlossener E-Mail-Task,
   abgeschlossener Termin (Event, Ende-Regel Haus 504). Rein ausgehende Aktivitäten
   resetten nicht. EmailMessage v1 out (OP-2).
5. **No-Retroactive strukturell:** Increment läuft **nur** im After-Insert-Zweig;
   es gibt keinen History-Scan (kein Rebuilder/Batch — im Gegensatz zu 504, das
   account-weit rebuildet). Alt-Tasks sind nie markiert; der Update-Zweig
   verarbeitet nur markierte Tasks (Rollback) und Reset-Übergänge.
6. **Delete-Rollback über Task-Marker** (`Missed_Call_Counted__c`): PO-Formulierung
   „deletion has to roll back the increment that call caused" ist genau Marker-
   Semantik; Recompute wäre bei „consecutive"-Semantik nach Teil-Löschung mehrdeutig
   und bräche No-Retroactive (History-Scan nötig). Marker bleibt bei true erhalten
   (Undo-Semantik), Undelete zählt nicht erneut (OP-3).
7. **Marker = Checkbox, nicht Formel:** AC-Sprache „marked" + List-View-Filter auf
   Checkbox ist trivial und deterministisch; eine Formel (`Streak ≥ 3`) würde zwar
   autofällig, aber der Trigger setzt/legt den Zustand auf jedem Übergang explizit
   fest — testbar statt abgeleitet.
8. **FLS read-only via PS** (AC8 über `editable=false`; Trigger-Write empiriziert
   403/413; Verifikations-Gate s. PS-Abschnitt). Kein Profil-Edit, kein Sharing-Change.
9. **Sharing: keine Auswirkung.** OWD/Sharing Rules/Rollenhierarchie unverändert;
   List Views respektieren die bestehende Kontakt-Sharing von Haus aus (Rep sieht
   nur seine Kontakte — PO-Anforderung erfüllt ohne Artefakt).
10. **List View = neue View** (nicht AllContacts erweitern): AC5 verlangt „genau die
    Markierten und nichts sonst" — das ist ein Filter, keine Spaltenfrage. Shape
    1:1 von Kritische_Kontakte/AllContacts (master, gemessen).

## AC-Abbildung (Reviewer-Row-Check)

| AC | Nachweis | Artefakt |
|---|---|---|
| AC1 (0→1) | Test: Insert `MissedCall`-Task → Streak=1, Marker-Task=true | `SCRUM542MissedCallStreakTest` |
| AC2 (2→3 + Markierung + Zahl/Datum sichtbar) | Test: zweiter MissedCall → Streak=3, `Try_Another_Channel__c`=true, Datum=ActivityDate; Layout+List-View-Spalten zeigen Zahl/Datum | Test + Layout + ListView |
| AC3 (erreichter Call → Reset) | Test: `ReachedCall`-Insert auf markiertem Kontakt → 0/false/null | Test |
| AC4 (Antwort/Treffen → Reset) | Test: `EmailContact`-Task + `MeetingEnds`-Event → Reset je einer | Test |
| AC5 (List View = genau Markierte) | Filter-Shape (oben) + E2E + Fixtures-Zählung (Tester zählt vor/nach) | ListView + E2E-Spec |
| AC6 (gelöschter Anruf zählt nicht) | Test: MissedCall (Streak 1) → Delete → Streak 0; 3. Anruf löschen → Marker false | Test |
| AC7 (keine Nachzählung) | **strukturell**: kein History-Scan im Handler (Reviewer-Check: Handler enthält keinen Task-SELECT über Bestandsdaten); Test: Update-Zweig incrementiert nie | Handler-Code + Test |
| AC8 (Layout sichtbar, kein Hand-Edit) | FLS-Test (readable/editable-Falsch-Upgrade + Trigger-Write-Unter-Read-only-Gate) + Classic-Layout-Zeilen; Lightning = Org-Step | FlsTest + Layout |

## Offene Punkte (blockieren die Implementierung NICHT)

- [ ] **OP-1 (PO):** Outcome-Betriebsregel — „verpasster Anruf = Task `Type='Call'`,
  **nicht** auf Completed, mit Versuchsdatum heute/früher;erreichter Anruf = Task
  completed." Reps müssen das so loggen; die Org hat keins der vorhandenen Status-
  felder für „nicht erreicht" (gemessen). PO bestätigt oder benennt ein anderes
  Erfassungsmuster (dann Minor-Change am Prädikat).
- [ ] **OP-2 (PO, non-blocking):** „Kontakt antwortet" = echte Eingangs-Mail
  (`EmailMessage`, 0 Zeilen in Test-Org) erst in v2; v1 deckt geloggte E-Mail-
  Aktivitäten (`Type='Email'`, completed) ab.
- [ ] **OP-3 (non-blocking):** Undelete eines gelöschten verpassten Anruf zählt nicht
  erneut (bewusst, sichere Richtung). Wenn gewünscht: After-undelete-Zweig + Test.
- [ ] **Org-Steps (→ @devops-agent beim Release, mit Read-back):** Lightning-App-
  Builder: 3 Felder auf der Kontakt-Seite platzieren + List View „Wechsle den Kanal"
  für Rep-Profile sichtbar machen (repo deckt Classic + FLS + View-Definition).
- [ ] **Bug-Ticket Task.Type (→ User/PO):** s. ⚠️-Befund oben — separates Ticket,
  nicht SCRUM-542-Scope.

## Deploy-Reihenfolge (Manifeste, House-Shape 541/413, je `<version>67.0</version>`)

1. `scr542-phase1-fields.xml` — `CustomField: Contact.{3 Felder}`,
   `CustomField: Task.Missed_Call_Counted__c` (Standard-Object-Feld auf Task:
   Skill `salesforce-sf-deploy-standard-object-fields`; `objects/Task/` fehlt im Repo
   → anlegen, kein `Task.object-meta.xml` erfinden).
2. `scr542-phase2-automation.xml` — `ApexTrigger: MissedCallStreakTrigger,
   MissedCallStreakEventTrigger`; `ApexClass: MissedCallStreakHandler,
   SCRUM542MissedCallStreakTest, SCRUM542MissedCallStreakFlsTest`;
   `PermissionSet: SCRUM542_MissedCallStreak`. Test-Level:
   `RunSpecifiedTests --tests SCRUM542MissedCallStreak*` (nur eigene Klassen —
   Org-Regel: ein breiter Lauf zur Zeit).
3. `scr542-phase3-listview-layout.xml` — `ListView:Contact.Try_Another_Channel`,
   `Layout:Contact-Contact Layout`.
4. **PS zuweisen + Read-back** (s. PS-Abschnitt) — vor Handoff, nicht nach.
5. ⚠️ Wenn Ganz-Repo-Validierung/Drift-Gate rot wird: **erst den ⚠️-Befund
   (Task.Type) prüfen**, dann SCRUM-542-Dateien diffen — master-Quellen kompilieren
   aktuell nicht gegen Test-Org.

## Test-Plan (Developer liefert Apex, Tester liefert E2E)

- `SCRUM542MissedCallStreakTest` — AC1–AC4, AC6 + Negativ-Fälle: Zukunftstermin
  zählt nicht; WhoId≠Contact ignoriert; `Send Letter` completed resettet **nicht**;
  Bulk (200 Tasks → 200 Kontakte, 1 Handler-Durchlauf); Doppel-Insert-Schutz über
  Marker (zweiter Lauf zählt nicht doppelt).
- `SCRUM542MissedCallStreakFlsTest` — 413-Shape: ohne PS unsichtbar (falsifizierbar),
  mit PS lesbar/nicht updatable, **Trigger-Write unter Read-only-PS succeeds** (Gate).
- E2E (Tester, frontdoor.jsp-Regel): List View zeigt genau markierte Kontakte;
  Kontaktseite zeigt Marker + Zahl + Datum; Rep kann nichts von Hand editing.
- Fixtures:Tester zählt Kontakt-Matches **vor** Abnahme (AC5 „genau … und nichts
  sonst" — Zero-Record-Kriterium ist ungeprüft, House-Regel).