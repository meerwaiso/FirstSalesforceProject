# SCRUM-504 Notizen (Developer) — harterkämpfte Befunde

Arbeitsstand: Branch `feature/SCRUM-504-last-contact`, Worktree `/home/fino/Desktop/SoftwareProjects/Salesforce/scr504-wt`.
Design: `docs/SCRUM-504-design.md`, Architect-Befunde: `docs/SCRUM-504-notizen.md` (zuerst lesen!).

## Org-Schritte (Reihenfolge aus Design)
1. Shapes check-only validieren → Deploy (Felder VOR referenzierenden Klassen)
2. Rebuilder runOnce() (Erwartung ~0 Änderungen, 325 Accounts / 1 Task / 0 Events)
3. Scheduler `0 0 3 * * ?` registrieren + CronTrigger-Readback
4. PS `SCRUM504_LastContact` zuweisen (CLI-User + menschlicher Test-Account) + Readback
5. FlexiPage/Placement (Account-Recordpage + Liste) vor "Testen"

## Befunde
- MAX(ActivityDate) wird von der Org abgelehnt (Probe 2026-12-04, wörtlich: "field ActivityDate does not support aggregate operator MAX") → designte Phase-A-Aggregat-Query unmöglich. Ersatz = 413-Muster (ORDER BY ActivityDate DESC, Id DESC + erster Eintrag pro Account in Apex); 413-ADR-1 dokumentiert dieselbe Schranke. Bound bleibt eingehalten: 4 SOQL (Task+Event+Account+User) + 1 DML ≤ 6+1.
- String.valueOf(Date) = ISO '2026-12-04'; Date.format() = lokal '04.12.2026' (Probe A) → Controller nimmt String.valueOf für ISO.
- Date-Relationaloperator (<) kompiliert und wirkt (Probe A); SOQL 'EndDateTime = null' kompiliert (Probe B, 0 Events im Org wie erwartet).
- sf apex run hat KEIN -q-Flag → nur -f <datei> (Probe-Fehlschlag 2026-12-04, dann --help gelesen).
- FieldDefinition hat keine Spalte 'EntityDefinition' (Probe-Fehler) — Feld-Existenz hat der Architekt bereits per Tooling-API belegt, kein Re-Probe nötig.
- Jira-Stand 2026-12-04: SCRUM-504 Assignee developer-agent, Status 'In Bearbeitung' ✓ (Ticket angenommen).
- Account-Update-Trigger-Overhead: CustomerDuplicateService.handleBeforeUpdate → candidatesFor queryt NUR wenn BillingCity/Website gefüllt; handleAfterUpdate enqueued nur bei pendingPairs (leer ohne Duplikate) → Limits-Fenster bleibt sauber, wenn Test-Accounts ohne City/Web angelegt werden. AccountLockClearHandler tut nur bei Lock-Release.
- 413-Templates gelesen (Kommandos in git history): Handler = mustWrite-Guard, frische sObjects (Explicit-Null schreibt NULL), gibt Integer zurück; Rebuilder = runOnce()/QueryLocator/finish no-op/Chunk 200; Scheduler 388 = global, execute startet nur Batch; FlsTest 413 = runAs-Describe-Muster (Standard User ohne PS: isAccessible=false; PSA; mit PS: true + isUpdateable=false); PS-Form 476/413 = fieldPermissions editable=false readable=true.
- fls-gate.py (scripts/): Testklasse, die neue Felder anfasst, MUSS 'System.runAs(' enthalten (runas_luecke, Zeile ~119) → alle drei Testklassen bekommen runAs. PS muss fieldPermissions für alle 4 Felder führen (A-Check).
- 497-Muster (SCRUM497DuplicateFlsTest): Account-/User-Fixtures via Database.insert(rec, allowSave=true) (Prod-Duplicate-Rule), User-Insert + Fixture-DML STRIKT vor runAs-Block (CI MIXED_DML, Haus 442).
- LWC-Haus-Stil (betreuungsuebergabe): import Apex-Methode aus '@salesforce/apex/...', @api recordId, imperatives await in try/catch; Tab-Target existiert in scr428ContactForm.js-meta.xml.
## Befunde Runde 2 (2026-12-05, Tests + PS-Abweichung)

7. **Design-Abweichung: zweite PS `SCRUM504_LastContact_System` (Edit-FLS).**
   Haus-Messung SCRUM-436/437 (2026-10-11): ein Trigger-/Handler-Write auf ein Feld
   wird von `editable=false` NICHT abgedeckt. Der Handler schreibt die drei
   Rollup-Felder bei jedem Aktivitäts-Speichern, und die Fixtures setzen Testwerte
   (stale Daten, `Is_Inactive__c`) in eigener DML. Fixture-User erhalten deshalb
   Read-PS + `_System`-PS (Muster SCRUM-442 / SCRUM-449). Der released Read-Scope
   bleibt unverändert read-only. → Architect im Review zustimmen oder auf
   apexClassAccess-Fallback umstellen.
8. **FlsTest nutzt einen eigenen Nur-Read-PS-User, nicht `rollupUser`.**
   `rollupUser` weist beide PS zu (Read + System/Edit) → `isUpdateable()` wäre true
   und die Read-only-Assertions wären falsch. FlsTest erzeugt die User inline
   (413-Vorlage) und weist nur `SCRUM504_LastContact` zu.
9. **Risiko Profil-Auto-Grant (Memory: 421 Read+Edit, 430 0 rows — unzuverlässig):**
   nach Batch 1 (Felder) mit `scripts/fls-check.sh Account Last_Contact_Date__c`
   messen, ob das Standard-User-Profil die neuen Felder automatisch granted. Falls
   ja → Negativ-Assertions im FlsTest falsch und die AC8-Wand neu denken
   (Eskalation an Architect).
10. **Deploy-Split (Haus-Regel „Helper allein"):** Batch 1 Felder → Batch 2 Handler
    allein → Batch 3 Rest (Trigger/Rebuilder/Scheduler/Controller/Fixtures/PS/LWC/
    Tests). Batches 1–2 validieren mit dem bestehenden grünen
    `SCRUM413LastRealContactDateFlsTest` als harmlosem `--tests`-Platzhalter
    (RunSpecifiedTests; eine Validate hat kein NoTestRun).
11. **Profil-Auto-Grant gemessen: NEIN** (fls-check nach Batch 1, 2026-12-05): das
    Standard-User-Profil grants die drei neuen Felder NICHT → FlsTest-Negativ-
    Assertions gültig. Kuriosum: das PS `AncCrmIntegrationUser` zeigt read=true auf
    den neuen Feldern, ist aber niemandem zugewiesen (wirkungslos).
12. **Batch 2 (Handler allein) gescheitert:** Validate verlangt „Test coverage of
    selected Apex Class is 0%, at least 75%" — der Platzhalter-Test deckt den Handler
    nicht ab. Die „Helper allein"-Regel gilt für GEÄNDERTE Helper mit alter live
    Version; der Handler ist NEU → in Batch 3 vereinigt (Handler + alle Verbraucher
    in einem Deploy). Standalone-Manifest `scr504-last-contact-handler.xml` entfernt.
    Lehre: `sf … | tail` verschluckt den Exit-Code → `&&`-Ketten lügen; Logs in
    Datei schreiben und Exit-Code getrennt prüfen.
13. **Org-Schritt-4-Konten:** CLI-User `devops-agent@cline.test` (fls-check-Live-
    Ausgabe) + menschlicher Test-Account `meerwais.osmani@resourceful-bear-6f1u4j.com`
    (Haus 418/421/428). Beide erhalten Read-PS UND `_System`-PS: der Nachtlauf läuft
    als CLI-User und der Tester fährt die UI-Session als Test-Account — Trigger-
    Writes brauchen Edit-FLS (Haus-Messung 436/437).

## Befunde Runde 3 (2026-12-05, Validate-Schleifen — je einer Pro-Zyklus)

14. **Plattform-/Sprach-Fakten (Test-Org, gemessen):**
    - Apex hat KEINEN `%`-Operator → Rest über `Math.mod()` („Found punctuation
      symbol or operator '%' that isn't valid in Apex" — auch im einfachsten
      `i % 30` reproduziert).
    - `System.assertNull` existiert NICHT → `System.assertEquals(null, x, msg)`.
    - `Schema.SObjectType.Account.fields.F` IST bereits DescribeFieldResult →
      `.getDescribe()` daneben falsch; Token-Form `Account.F.getDescribe()` gut.
    - Variablenname `list` vom Parser abgelehnt („Unexpected token 'list'")
      → `listOut`.
    - Event-Insert: `ActivityDateTime` PFLICHT (describe sagt nillable=true —
      Record-Type-Durchsetzung) UND `DurationInMinutes` PFLICHT UND das
      Zeit-Dreieck konsistent: ActivityDateTime = Start = EndDateTime −
      DurationInMinutes („Duration and EndDateTime must match" / „Event duration
      cannot be negative"). All-Day (EndDateTime=null) ohne Dreieck-Prüfung.
    - TZ-Falle: `Date.today()` im Test-Rumpf (Org-User Europe/Berlin) vs. im
      runAs-Block (Fixture: America/Los_Angeles) — CET-Morgen = LA-Vortag →
      Grenzttests (90/91) schlugen um einen Tag fehl. Fix: `closerToday()`
      (runAs closer). DateTime-Vergleiche sind absolute Instants → TZ-sicher.
    - LIMIT-1-Einzelzuweisung wirft bei 0 Zeilen QueryException → Listenform
      für NOT_FOUND-Pfade.
    - Coverage-Regel greift PRO Komponente: EventTrigger 45,8 % (Dezimal-Komma
      im CLI-Output!) weil der after-UPDATE-Pfad ungetestet → 2 Tests ergänzt
      (Event-Update, Task-Delete) → 27/27.
15. **CLI 2.150.6 `--tests`:** kommagetrennte Liste = EIN Name → Tests Ran: 0 →
    „coverage 0%" auf allen Komponenten. Leergetrennt oder Flag wiederholen
    funktioniert (alt Memory „comma-list" war für ältere CLI — korrigiert).

## Befunde Runde 4 (2026-12-05, Org-Schritte 2–5 + Placement)

16. **CronTrigger-Readback (Org-Schritt 3):** Tooling-Query auf `CronTrigger` UND `CronJobDetail` → "sObject type ... is not supported" (gemessen, CLI 2.150.6). **Apex-SOQL funktioniert:** `[SELECT Id, CronExpression, NextFireTime, State FROM CronTrigger]` → eigener Job `08eWU00000w1yQmYAI`: expr=`0 0 3 * * ?`, next=2026-12-05 02:00:00 (= 03:00 CET; NextFireTime wird in UTC gezeigt), state=WAITING. Die von `System.schedule` zurückgegebene ID IST die CronTrigger-ID. Ein bestehender 3-Uhr-Job (`08eWU00000pg0ztYAA`) koexistiert — kein Konflikt.
17. **QuickAction:** Retrieve `QuickAction:Betreuungsuebergabe` → "Entity of type 'QuickAction' named 'Betreuungsuebergabe' cannot be found" → die 410er Quick Action existiert in Test-Org NICHT und war nie Quelle (`objects/User/quickActions/` leer). Keine QA für 504: keine belegte Metadaten-Form (410-Design-Skizze unvollständig). Widget-Zugang = RecordPage-FlexiPage; Aktivierung = Setup-UI-Zuweisung (SCRUM-460 gemessen 2026-11-01).
18. **Placement (Org-Schritt 5) im Haus-Muster:** `scr504AttentionList` += `lightning__UrlAddressable` (Target von customerduplicates/customercreate → Route `/lightning/cmp/c__<name>`; 497 maß: `/lightning/c/<DevName>` bounced zu Seller Home); WebLink `Account.Open_LastContact_Attention_List` → `/lightning/cmp/c__scr504AttentionList` (497-Klon, openType=replace); AppPage `SCRUM504_Attention_List` (497-Klon, defaultAppHomeTemplate); RecordPage `SCRUM504_LastContact` (411-Template-Klon, sobjectType=Account, feld-frei). Deploy + Readback: FlexiPage-Zensus zeigt beide Seiten, WebLink-Query zeigt den Link. Route-Casing unverifiziert (497-Beispiel durchgehend lowercase; hier exakter API-Name) — Tester verifiziert beim ersten Öffnen.
19. **FlexiPage-Validierungs-Fakten (gemessen):** (a) `<description>` ≤ 255 Zeichen ("Value too long for field"); (b) "The facet sidebartabs is defined by a component in the FlexiPage but not actually used" → Activity/Sidebar-Scaffolding des 411-Templates ist für den Account-Klon ungültig → 3 Blöcke (activityTabContent/sidebartabs/sidebar) entfernt → validate grün. Manifest-Member: WebLink = `Account.<Name>`, FlexiPage = bloßer Name. WebLink-SOQL: `DeveloperName` existiert nicht → `Name`.
20. **All-Day-Event (Design-Offener Punkt, gemessen via REST):** Create mit `ActivityDate` + `ActivityDateTime=...T00:00:00` + `DurationInMinutes=0` → Start=End=midnight, Duration=0 — **EndDateTime ist NICHT null** (die Null-Form stammt aus den Test-Fixtures). `DurationInMinutes` ist PFLICHT (REQUIRED_FIELD_MISSING gemessen). Beide Formen deckt die Handler-Regel (`EndDateTime <= now` bzw. Null-Zweig). UI-Form (IsAllDayEvent-Flag) nicht verifiziert — kein Browser-Zugriff.
21. **fls-gate:** `python3 scripts/fls-gate.py` → "FLS-Gate grün." (A: ok für alle drei Felder, beide PS).
22. **Rebuilder-Ergebnis (Org-Schritt 2):** Job `707WU00001YR4vWYAT` Completed, 0 Errors, 2/2 Chunks (325 Accounts / 200). Vor/her: 0 von 325 Accounts mit `Last_Contact_Date__c` → **0 Änderungen** (Sollwert "~0" ✓ — der einzige Task in der Org erfüllt die Zählkriterien nicht).
