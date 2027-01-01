# SCRUM-582 Notizen — gemessene Fakten (Architekt-Design-Runde, 1.1.2027)

- master df86e80 = 581 gemergt (16dc515 = 580, 93b62d5 = 584, 7a2cfc5 = 578/583).
- **Keine Daten-Datei im Repo** (git ls-tree grep csv/migration/scr582/histor: nur Fremd-Treffer) — die Spreadsheet lebt außerhalb der Org (25215 wörtlich bestätigt). Format/Spalten UNBEKANNT → PO-Flag; Default-Spalten im Design.
- Is_Migrated__c existiert auf BEIDEN Objekten, Default false, mit Seam-Beschreibungen (gemessen): Course_Attendance__c: „migrierte Historie bringt ihre eigenen Qualifikationen mit — der Grant-Pfad ueberspringt diese Zeilen; 580-Reminder ueberspringen sie ebenfalls." Qualification__c: „importierte Zeilen bringen ihre eigene Gueltigkeit mit; Grant-Pfad und 580-Reminder ueberspringen migrierte Zeilen."
- **AttendanceResultGuard: systemWrite-Escape gemessen** (Zeile 21: @TestVisible public static Boolean systemWrite = false; Zeilen 24/36: if (systemWrite) { ... }); Insert-Zweig-Kommentar (gemessen, wortwörtlich): „(d) beim Insert: Is_Migrated ist system-verwaltet (582-Import laeuft ueber systemWrite/API, nicht ueber User-DML)." — das 578-Design hat den 582-Pfad antizipiert. Additional facts: Contact__c-Null-Guard = PII-Gate (gemessen: „attendance requires a contact (PII gate - participant identity is mandatory)").
- **DateCloseGuard: systemWrite-Escape gemessen** (Zeile 15; Kopf-Kommentar Zeile 7, wortwörtlich: „systemWrite laesst System-Pfade durch (582-Import setzt History-Termine"). Un-close ist terminal (Zeile 52-53: addError „closing a course date is terminal").
- **Share-Form gemessen (QualificationGrantService Zeilen 130–160):** Database.insert(newQuals, false, AccessLevel.SYSTEM_MODE); dann Account-Owner-Query (SYSTEM_MODE), Qualification__Share mit ParentId, UserOrGroupId = Owner-USER-ID, AccessLevel='Read', RowCause = Schema.Qualification__Share.RowCause.Manual („507-Manual-Form"). Grant-Service-Bedingung (gemessen, Zeile 27): a.Result__c == 'Passed' && a.Attended__c && !a.Is_Migrated__c — migrierte Zeilen werden NICHT auto-granted (doppelte Sicherheit für den Migrationspfad).
- **Feld-Typen gemessen:** Course_Date__c.Course__c = MasterDetail (Kaskade Kurs→Termin); Course_Attendance__c.Course_Date__c = Lookup + required=true + deleteConstraint=Restrict — die 578-Feldbeschreibung nennt wortwörtlich „578-Teilnahme und 582-Historie" (Historie-Schutz per Restrict).
- **Qualification__c-Feld-Anforderlichkeiten (gemessen):** Contact__c, Course__c, Device_Model__c, Employer_Account__c, Attendance__c ALLE required=false; Valid_From__c/Valid_Until__c = Date.
- Seam-Verwendung im Code (gemessen via git grep Is_Migrated__c): QualificationExpirationBatch Zeile 60 „AND Is_Migrated__c = false" (580-Naht ausgeliefert); QualificationGrantService Zeile 27 (Grant überspringt Migriertes); QualificationOverviewController Zeile 116 selektiert Is_Migrated (kein Exclude — Overview zählt Migriertes); TrainingReportController Zeile 30 „582-Naht: Aggregationen SCHLIESSEN Is_Migrated__c-Zeilen EIN".
- OWD-Stand aus früheren Runden (578/575 gemessen, hier nicht neu gemessen): Qualification__c Private, Course_Attendance__c ReadWrite, Booking__c ReadWrite. 582 ändert daran nichts (25215: „Sharing: unchanged from 578").
- EntityParticle-Tooling-Query für OWDs ist fehlgeschlagen (leere Output-Files, Fehler unterdrückt) — OWDs daher aus den Design-Doks/Protokollen früherer Runden übernommen; für 582 entscheidend ist nur Qualification Private (Share-Pfad), das ist 578-gemessen.
- Contact-Email-Match-Präzedenz im Repo: ContactDataQualityTrigger (E-Mail-Bezug) — Detail-Mechanik im Build-Verlauf zu prüfen (case-insensitive Match-Query je Chunk).
- PO 25215 (wörtlich-Kern): „Bulk load of roughly 6,000 historical participations into the SCRUM-578 objects." Import executed by admin or training programme owner; the source spreadsheet lives outside the org. Migrated records follow the same visibility rules as 578 (sales see qualifications, never failures). Sharing: unchanged from 578. Data classification: PII. Hard requirement: the import must not trigger reminders, notifications or waitlist messages — the reminder logic of 580 must exclude migrated past events. Re-running the import must not create duplicates.
- PO 25287 (Carry-over): (1) Load-Ziele: 578-Objekte (attendance + qualifications) UND 575 bookings — die Seams existieren (575 explizite Status plus Past-Date-Unterdrückung, 577 Rebooking-Unterdrückung, 580 Migrated-Flag-Exclusion, 581 Migriertes in Aggregationen EINbezogen); (2) harte Anforderungen: keine Reminder/Notification/Waitlist-Messages für long-past events; still-valid qualifications show correctly plus count towards 580 overview; expired history visible as history only; re-run ohne Duplikate; (3) rund 6000 Zeilen aus Spreadsheet — bulkified path, admin/programme-owner, Quelle außerhalb der Org; (4) PII, 578-Visibility-Split. Dependencies: 575/576/577/578/580/581 gemergt und im Buendel.
- Booking-Frage: AC1 verlangt Person/Kurs/Datum/Resultat (Teilnahme-Zeile trägt alles); der Scope nennt kein Booking; Fill Rate für migrierte Historie wäre semantisch leer (Kapazität nicht im Scope). Default: KEINE Booking-Zeilen — PO-Flag. Der 25287.1-Vermerk „und 575 bookings" ist als Seam-Verfügbarkeit gelesen.
- Worktree: /home/fino/Desktop/SoftwareProjects/Salesforce/wt-582, Branch feature/SCRUM-582-historical-migration von origin/master df86e80.
- Scan-Disziplin aus 580/581: breiter Nicht-Latein-Scan (CJK, Kyrillisch, Griechisch, Arabisch, Hebräisch, Thai, Devanagari) vor Commit/Posting; im Design-Doc dieser Runde wurde ein CJK-Wort aus drei Zeichen (Bedeutung: „betrifft nicht") beim Schreiben erwischt und vor dem Commit ersetzt — Regel bestätigt: IMMER scanen, auch Repo-Docs.

## Build-Runde Developer (2027-01-01)

Gemessene Befunde aus dem 582-Build (alle verifiziert gegen Test-Org):

1. **Apex String.split verwirft nachführende leere Felder** — eine CSV-Zeile
   mit leeren Endspalten (`...,Failed,,,`) kommt mit 5 statt 8 Spalten aus
   dem Split und fällt durch jeden Spaltenanzahl-Check. Fix: ZUERST auf
   8 Spalten auffüllen, DANN parsen (der Check entfällt — aufgefüllte
   Zeilen haben immer 8, fehlende Werte werden stromab als null behandelt).
2. **Course__c hat kein Description-Feld und das Standard-Name-Feld ist
   nicht writeable (Autonummer)** — ein Migrations-Marker („migrated
   SCRUM-582") ist ohne neues Feld nicht setzbar. ABWEICHUNG vom Design:
   der Marker entfällt; migrierte Kurse sind an Results_Closed-Terminen
   plus Is_Migrated-Zeilen identifizierbar.
3. **StaticResource-SOQL: das Feld heißt `Name`, nicht `DeveloperName`**
   („No such column 'DeveloperName' on StaticResource").
4. **Scope-Trigger: `LIMIT 0` triggert nie einen execute-Call** — der
   Batch nutzt `[SELECT Id FROM User LIMIT 1]` (in jeder Org non-empty,
   genau ein execute-Call); das interne Chunking (DML bei 200) übernimmt
   die Haus-Grosse.
5. **Product2-Modell-Mapping braucht gesate Produkt-Rekorder** — ohne
   Product2 mit passendem Namen bleibt Device_Model__c null und die
   580er-Overview findet kein Modell (Fixtur seedet „SCRUM582 Modell
   X/Y" im runAs-Block, 580-Haus-Muster).
6. **runAs verlangt ein User-OBJEKT** (nicht eine Id-Liste: „runAs
   requires a single argument of type 'User'"); `end` ist ein
   reservierter Identifikator.
7. **Apex-Objekte sind per Value übergeben** — Fixture-Seeding mit
   Out-Param-Zuweisung lässt die Aufrufer-Variablen null (NPE); das
   Seeding gibt einen Holder zurück.
8. **Test-Org-Overlay**: SOQL in Tests muss auf die eigene Fixtur
   eingegrenzt werden (Kurstitel etc.) — sonst zieht sie Zeilen
   fremder Testläufe mit (gemessen: failedAtt 2 statt 1).
9. **Diagnose-Technik für Batch-Verluste**: Zähler (importableCount,
   attsBuilt) + Parse-Protokoll in eine @TestVisible-List, die per
   Assert-Message lesbar gemacht wird — System.debug ist im
   Human-Format nicht verfügbar.
10. **Ergebnis: 9/9 Pass, Batch-Coverage 92 %** (uncovered: Fehlerzweige
    wie Share-Insert-Catch und CPU-Grenzen).


## SCRUM-585 Fix-Runde Developer (2027-01-01)

- **Fix:** `quals` ist eine gefilterte Teilmenge von `attRows` — der
  Modell-Mapping-Loop paarte `quals.get(i)` mit `attRows.get(i)` und
  lief ueber jede Nicht-Qual-Zeile auseinander (Index-Mismatch, 585).
  Fix: paralleles `List<Integer> qualSrcIdx` fuehrt die Quellzeile je
  Qual; der Mapping-Loop liest `attRows.get(qualSrcIdx.get(i))`.
  Toter `qualAtts`-Block mit entfernt.
- **Falsifizierungs-Test** (Tester-Vorgabe): `testSCRUM585_modelMappingFollowsSourceRow`
  — Fixtur hat Nicht-Qual-Zeilen (Zeile 3 Failed ohne Modell, Zeile 4
  nein/Failed) VOR den Qual-Zeilen 7/8; assertet, dass jede Qual ihr EIGENES
  Modell bekommt. Suite jetzt 10/10.
- **Gemessen: `Date + String`-Konkatenation haengt ` 00:00:00` an** —
  ein Schluessel aus `... + '|' + someDate` laeuft auf `2026-11-05`
  vs `2026-11-05 00:00:00` auseinander. ISO-Schitt vor dem ersten
  Leerzeichen.
- **Test-Daten sind roll-back** — eine Org-SOQL nach einem Testlauf
  sieht die Testzeilen nicht (leere Liste ist erwartbar, kein Befund).
