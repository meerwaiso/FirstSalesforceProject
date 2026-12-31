# SCRUM-578 Notizen — gemessene Fakten (Architekt-Design-Runde, 31.12.2026)

- master 05fa2b2 = 574+575+576+577 gemergt (1139437, d72aae8, d05b625, 05fa2b2).
- Course_Date__c.Trainer__c = Lookup(**User**); Course_Trainer__c.Trainer__c = Lookup(User) — Trainer sind User-Personen.
- Course_Device_Model__c.Product__c = Lookup(**Product2**) — Geraetemodelle sind Standard-Produkte.
- Course_Date__c.Course__c = MasterDetail → Course__c; Course_Date__c OWD = ControlledByParent.
- OWD gemessen: Course__c Read, Booking__c ReadWrite, Cancellation_Fee__c ReadWrite; enableHistory=false in allen gelesenen object-meta (578-Audit: enableHistory + trackHistory noetig).
- Course__c Felder: Price__c, Program_Owner__c (577), Qualification_Never_Expires__c, Qualification_Valid_Months__c, Title__c — Gueltigkeits-Felder liegen schon auf dem Kurs (574).
- Training-PS-Serie auf master: 574_Training_Management, 574_Training_Viewer, 575_Booking_Staff, 575_Booking_Viewer, 576_Fee_Management, 576_Fee_Viewer, 577_Viability_Control.
- 575-PII-Gate-Muster (Design-Zeile 26): Contact__c Lookup required=false + Apex-Null-Guard — required-Felder verweigern fieldPermissions (SCRUM-505 Messung); Identität hinter Contact-FLS; OWD ReadWrite.
- Contact traegt DREI Legacy-Trigger (ContactDataQuality, ContactLeftGuard, ContactLoeschanfrage) → ein vierter waer Hausregel-Bruch → Employer-Change per nightly Reconcile-Batch (eventual ≤ 24 h, dokumentierte ehrliche Grenze).
- Techniker_Qualifikation__c existiert (Einsatz-Domaene: Gueltig_Bis__c, Qualifikation__c, Techniker__c) — andere Domain, nur Form-Hinweis.
- PO 25199: Erfassung = nur zugewiesener Trainer; Qualifikation lesen = Kontoteam des AKTUELLEN Arbeitgebers + Programm-Manager; Employer-Change muss frueheren Arbeitgeber-Zugriff entziehen — „sharing requirement, not just a field filter", Mechanik = Architect-Entscheidung; PII-Klassifizierung.
- PO 25246 Carry-over: 575-PII-Gate, 577-System-Flag/Guard-Muster (Decision-Feld-Lebenszyklus = Haus-Beispiel), 582-Naht (Import respektiert explizite Status, unterdrueckt Notifications/Reminder; 577-Past-Date-Naht = Praezedenz).
- Addendum (25212/Beschreibung): attended/not attended + passed/failed; Vertrieb sieht Qualifikation+Gueltigkeit, NIE Fehler/Nichtteilnahme; geschlossene Termine nur Owner-Korrektur mit Pflicht-Grund; Audit (field history or equivalent).
- Design-Entscheidungen 578: explizites Close (Results_Closed__c, terminal) als Default + PO-Flag (b) fristbasiert; Qualification__c OWD Private + Share auf aktuellen Kontoeigentümer + viewAllRecords in 574-Management-PS; Attendance OWD ReadWrite + FLS-Gate auf Fehler-/Teilnahmefeldern; KEINE Notifier in 578 (580 ist der Meldungs-Ticket); Is_Migrated__c auf beiden Objekten (582-Seam); VR SCRUM578_Result_Rule (Passed erfordert Attended); rejectDelete auf Attendance; Team-Flaeche fuer Qualifikationssicht = PO-Flag (Role-Share vs 580-Surface).
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-578, Branch feature/SCRUM-578-attendance-qualification von origin/master 05fa2b2.
## Developer-Notizen (Build-Runde, 31.12.2026)

- **Shape-Oracle-Befund (gemessen, Dry-Run 0AfWU00000eO4Ej0AK):** "Cannot set
  sharingModel to ReadWrite on a CustomObject with a MasterDetail relationship
  field" - MD auf Course_Date__c UND OWD ReadWrite (beide Design-Wuensche) sind
 plattformausschliessend. Course__c OWD Read + ControlledByParent-Erbe haette auch
  unter MD jeden Nicht-Owner-Trainer vom Erfassen ausgeschlossen (AC1 taub).
Resolution: Lookup + required=true + deleteConstraint=Restrict = 575-Haus-ADR
  wortwuertlich (Booking__c.Course_Date__c-Doku zitiert 578-Teilnahme selbst:
  "Kaskadenloesung wuerde Historie zerstoeren"). Design-Abweichung im Feld-
  description + Jira-Handoff dokumentiert; Architect bitte im Review gegenlesen.
- enableHistory=true auf beiden neuen Objekten: Form noch unbestaetigt (kein
  Bestandsobjekt mit enableHistory=true) - Dry-Run ist das Shape-Oracle.

## Build-Runde Phase 3 (31.12.2026)

- enableHistory=true auf beiden neuen Objekten: vom Shape-Oracle bestaetigt
  (Dry-Run 0AfWU00000eO4Hx0AK Succeeded).
- PS-Erweiterungen gegen das Design: 574-Mgmt bekommt EDIT auf dem
  Korrektur-Pfad (Attended/Result/Correction_Reason + alle Stempel-Felder)
  + Course_Attendance__c object edit - Design sagte "read on all fields",
  aber der Owner-Korrektur-AC ohne Edit-FLS unausfuehrbar (Guard stampft
  Corrected_By/At im USER-Kontext, Haus-576-Muster: Stempelfelder editierbar
  in der Personen-PS). Trainer-PS (neu, SCRUM578_Training_Results):
  Recorded/Corrected-Stempel editierbar aus demselben Grund.
- 575-Viewer: Qualification-Object-Read + 4 Feld-Eintraege (Design).
- Layouts + Tabs nach dem 577-Praezedenz-Befund (alle user-facing Felder
  auf Layouts): 2 neue Object-Layouts, Results_Closed__c auf dem Course
  Date Layout, 2 Tabs.
- Test-Fixturen: Course_Trainer__c-Junction VOR Trainer__c-Setzung noetig
  (574-G1 "trainer not approved", gemessen an CourseDateHandler:124).
- testFls: ALLE mkUser calls vor jeglicher Nicht-Setup-DML (MIXED_DML-
  Reihenregel); ein startTest-Paar pro Methode (FinalException-Falle).
- testAC4: Contact OwnerId=formerOwner + Update in runAs(formerOwner) -
  Sharing-sicher unter jedem Contact-OWD-Modell.
- testMigrated: beide Zeilen Is_Migrated=true (erste Fassung lies eine
  nicht-migrierte Zeile -> Grant -> 0-Assert haete rot werden).


## Test-Runde (31.12.2026, Laeufe 1-15) - Endergebnis 13/13 Pass, Coverage >=85%

### Endergebnis
- Suite: 13/13 Pass (Synchronous-Run /tmp/cov578o.json, Deploy 0AfWU00000eO7Kf0AK).
- Coverage: EmployerChangeReconcileBatch 93%, QualificationGrantService 94%,
  AttendanceResultGuard 90%, EmployerChangeReconcileScheduler 100%,
  DateCloseGuard 90%, CourseAttendanceTrigger 100%.

### Gemessene Plattform-Fakten (die teueren Lektionen)
1. **Share-Dopplung**: Private OWD materialisiert den Record-Owner als
   implizite Share-Zeile (RowCause='Owner', nicht loeschbar - Diagnose
   via Probe-Exception in wegwerf-Apex). Ein Grant pro Qualifikation
   erzeugt 2 Zeilen im Share-Query. Test zaehlt NUR RowCause='Manual'.
   Wenn Manual-Ziel == Record-Owner: Plattform ueberschreibt die
   Manual-Zeile stillschweigend (allOrNone=false) - Outcome korrekt.
2. **Describe MUSS inside runAs erzeugt werden**: aussen erzeugte
   Describe-Snapshots spiegeln den Running-User, auch wenn
   isAccessible() spaeter in runAs(victim) aufgerufen wird (Lauf 5:
   Viewer/Trainer/OohnePs lasen alle devops-agent-Rechte).
   Haus-Muster 576: `Type.sObjectType.getDescribe()` INNERHALB runAs.
3. **MIXED_DML**: Nicht-Setup-DML nach PSA-Seeds feuert
   MIXED_DML_OPERATION ("original object: PermissionSetAssignment") -
   Loesung: runAs(RunningUser)-Savepoint um das Nicht-Setup-DML
   (Id ruId = UserInfo.getUserId(); User ru = [...WHERE Id = :ruId];
   SOQL laesst KEINEN Method-Call im WHERE - Bind-Variable!).
4. **Ein startTest/stopTest-Paar pro Methode** (Hausregel, verletzt in
   Lauf 11: FinalException "Testing already started").
5. **Delete reaches the before-delete trigger nur ohne Child-Referenz
   UND ohne Delete-Rechtfertigung-Problem**: ein Attendance mit
   Qualifikations-Child wurde von der Plattform VOR dem Trigger
   blockiert. Test-Fixtur: zweiter Attendance mit Result='Failed'
   (kein Grant -> kein Child) -> Trigger-Zweig 100% abgedeckt.
6. **Close-Guard-Person-Gate ist sharing-vor-guard**: fremde Nutzer
   werden am Sharing geblockt, bevor der Guard feuert (577-AC2-Muster)
   - der addError-Zweig (Zeile 74) bleibt unter Standard-Sharing
   unerreichbar; systemWrite-Zweig + Program_Owner-Zweig +
   irrelevant-Update-Zweige per Fixtur abgedeckt (90%).
7. **575-PS-Patch war in Lauf-5-Variante nie auf dem Disk** (Anker-
   Replacement still gescheitert) - Qualification-Eintraege fehlen.
   PS-Datei neu geschrieben; Description <=255 chars (Deploy-Reject
   sonst).
8. **Agent_Field_Access vor 578-Feldern veraltet** (625/84) - mit
   scripts/agent-field-access.py regeneriert: 643 Felder / 86 Objekte,
   deployed (0AfWU00000eO5Yz0AK). Anonyme Apex-Sessions sahen die
   578-Felder vorher als "No such column" (FLS, nicht fehlend).
9. **578-PS war zugewiesen an niemanden** (Deploy != Assign) -
   via Apex PermissionSetAssignment an devops-agent + Meerwais
  .osmani gelegt, Read-back PSA_ROWS=2. FLS-Read-back durch echte
   Session (anon als devops-agent): Attendance- + Qualification-
   Felder querybar.
10. **Anker-Falle bei replace()**: ein gemeinsamer Fixture-Anker
    (besitzer/kurs/termin/addDays(30)) matched in MEHREREN Test-
    methoden - t.replace() kopierte den Block ueberall hin.
    Replace-Anker immer auf methodeneindeutigen Text beschraenken
    und danach per Zaehlung verifizieren.
11. **#-Platzhalter-Kommentare**: die '#word#'-Replace-Kette erzeugte
    mehrfach Comment-Fortsetzungszeilen ohne '//' (Compile-Fehler
    'Unexpected token'). Regel: finale Kommentartexte direkt schreiben,
    keine Platzhalter-Ketten; vor Deploy immer auf '#'zeilen + CJK
    scannen.
12. **CJK-Artefakt** (zeichenfolge U+8BB0 U+5F55) einschleichend in einen Kommentar - vor
    jedem Commit/Deploy pruefen (Hausregel, hier erneut bestätigt).

### Org-Steps (fuer Release-Doku / DevOps)
- CRON EmployerChangeReconcileScheduler: NICHT gescheduled (577-Praezedenz:
  Release-Org-Step). Vorschlag: '0 30 5 * * ?' (Haus-Slot 05:30 frei).
- Lightning-Platzierung der beiden neuen Objekte: DevOps-Release-Step
  (LRP nicht in Source Control).
- Prod-PS-Zuweisung: SCRUM578_Training_Results + geaenderte 574/575 +
  Agent_Field_Access an devops-agent@cline.de + Meerwais Osmani.


## SCRUM-583 Fix (31.12.2026, Head b70050c)

- Defekt (Tester-Befund): EmployerChangeReconcileBatch riss unbeteiligten
  Kontakten im selben Chunk die Manual-Shares ab - oldAccountIds sammelte
  aus ALLEN Chunk-Zeilen und die Share-SOQL scopete ParentId auf den
  ganzen Chunk.
- Fix: oldAccountIds nur aus Drift-Zeilen; ParentId-Raum =
  newAccountByQual.keySet(); Guard !qualIds.isEmpty().
- Regressionstest testAC4_kollateralschadenUnbeteiligterKontakt: zwei
  Kontakte gleicher Account, einer driftet A->B - Share des Bleibenden
  (RowCause='Manual', Befund 1) muss ueberleben. Suite 14/14 Pass,
  Batch-Coverage 95%, Deploy 0AfWU00000eO83p0AC.
- Hinweis Re-Test: der Live-Fixtur-Bestand des Testers ist verschmutzt
  (C2-Shares sind weg, der Batch stellt Verlorenes NICHT wieder her -
  er managt nur Drift-Zeilen). Mit neuen Kontakten pruefen.
