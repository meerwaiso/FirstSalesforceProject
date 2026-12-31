# SCRUM-578 Notizen (tester-agent)

## Org-Stand (gemessen 31.12.2026, Head 8723b1a)
- CourseAttendanceTrigger deployed; Qualification__c + Course_Attendance__c: 0
  Records (Dev-Evidenz ist Test-Kontext, Org sauber).
- PSA SCRUM578_Training_Results: 2 Zeilen (005WU000017tEKLYA2, 005WU000017tBhRYAU).
- Tabs in Org: Course_Attendance__c + Qualification__c (TabDefinition 2 Zeilen).
- Layout: Results_Closed__c (Label 'Results closed') auf Course Date Layout (Edit).
- Course_Trainer__c-Junction: Course__c + Trainer__c. Course_Device_Model__c:
  Course__c + Product__c (Product2, 3 Bestands-Produkte vorhanden).
- Guard-Messages (fuer Live-Asserts): 'SCRUM-578: course attendance records
  cannot be...' (Delete), '...stamps and Is_Migrated__c are system-managed...'
  (UPDATE-only!), 'attendance requires a contact' (PII), 'the date is closed -
  only the...' (nach Close fremd), 'only the assigned trainer or the...'
  (vor Close fremd), 'a correction reason is...' (Grund fehlt),
  'closing a course date is terminal - ...' (Reopen).
- Is_Migrated: Stamp-Guard feuert nur auf UPDATE (old != new) -> Insert mit
  Is_Migrated=true ist erlaubt (582-Import-Pfad) -> Migrations-Naht live testbar.
- 574-PS: Qualification read (Contact/Device_Model/Valid_From/Valid_Until/
  Employer_Account/Attendance/Course) + viewAll; Attendance ALLE Felder inkl.
  Korrektur-Edit; Results_Closed read/edit. 575-Viewer: Qualification-Object-Read
  + 4 Felder (Contact/Device_Model/Valid_From/Valid_Until). KEINE Attendance-Rechte.

## Testplan (live, Pruefframe 25249)
- Seed: Account A (Owner = Meerwais-User), Account B (Owner = CLI-User);
  Kurs E1 (12 Monate, Modell X+Y), Kurs E2 (Never_Expires, Modell X);
  Junction vor Trainer__c (574-G1); Termine T1(T+1,E1)/T2(T+2,E2)/T3(T+3,E1)
  -- GLEICHE TERMINE MEIDEN: 574-G2 Doppelbelegung Gleicher-Trainer-pro-Tag!
  Kontakte C1/C2 (Account A), C3 (Account B).
- AC1: VR (Passed ohne Attended -> Fehler), PII-Gate (Contact null -> Guard-
  Fehler), Erfassung durch CLI (= Trainer UND Owner), Close durch CLI,
  Reopen -> terminal-Fehler, Korrektur nach Close ohne Grund -> Fehler,
  mit Grund -> Save + Stempel, Delete-Reject (Failed-Attendance ohne Child,
  Befund 5: Child-Attendance blockiert die Plattform VOR dem Trigger).
- AC2: Passed E1 -> 2 Qualifikationen (X,Y), Valid_Until = Valid_From+12M,
  Employer_Account-Rollup = A, Share Manual->Meerwais (Befund 1: Owner-Zeile
  implizit, nur RowCause='Manual' zaehlen; Manual-Ziel != Record-Owner ->
  Zeile ueberlebt). Idempotenz: Update -> keine Duplikate.
  Never-Kurs E2 -> Valid_Until LEER.
- AC3: Nachbuchung T3/C1 -> neue Zeilen (X,Y), alte Zeile (E2/X aus AC2)
  unveraendert; (C1,X) Count = 2 mit unterschiedlichen Attendance-Ursprüngen.
  Fixture-Artefakt: Nachbuchung am selben Tag -> Valid_From identisch
  (ehrlich vermerken).
- AC4: C1 von A nach B; Batch manuell (Scheduler NICHT gescheduled);
  Post: Employer_Account = B, Manual-Share Meerwais WEG (Entzug),
  CLI-Zeile存在 (Owner/Manual-Merge documented), C2 (bleibt in A): Share
  Manual->Meerwais bleibt. Batch asynchron -> Python-Polling.
- Negativ: SCRUM578_TesterAccessTest (describe INSIDE runAs, Befund 2!):
  ohne PS alle 3 Objekte geschlossen (577-Befund: OWD gewaehrt keine
  Objekt-Permission); Trainer-PS: Attendance-Felder editierbar, Qualification
  NICHT (eng halten, falls PS kein Object-Eintrag hat); Viewer-PS:
  Qualification-Felder read, Attendance-Felder unsichtbar; 574-Mgmt:
  Correction-Edit (Abweichung), Qualification read.
- E2E: 'Results closed' auf Termin-Record (T1, Label gemessen).
- AC4-Wortlaut/Notifier: KEINE in 578 (580-Ticket) -- keine Notifier-Asserts.

## Pitfalls (Dev-Notizen, uebernommen)
- Befund 1 Share-Dopplung, Befund 2 Describe inside runAs, Befund 3
  MIXED_DML runAs(RunningUser)-Savepoint, Befund 5 Delete-Child-Plattform-
  Blockade, Befund 6 Sharing-vor-Guard (Close-Guard-Fehlerzweig unerreichbar
  -- nicht als Luecke jagen), Befund 8 Agent_Field_Access (643 Felder, deployed).
- ASCII-only Apex (em-Dashes haben 577/578 mehrfach gebrochen).

## finales Ergebnis 31.12. 23:10 (Tester) — URTEIL ROT (AC4-Defekt)
- AC1 GRUEN live: VR 'Result Passed requires Attended' BLOCKED; PII-Gate
  'attendance requires a contact' BLOCKED; Trainer-Erfassung gespeichert;
  Close T1+T2; Reopen BLOCKED ('terminal - cannot be reopened');
  Korrektur ohne Grund BLOCKED ('a correction reason is required');
  mit Grund gespeichert + Corrected_By/At gestempelt; Delete-Reject
  ('cannot be deleted - correct them instead').
- AC2 GRUEN live: Passed E1 -> 2 Qualifikationen (X,Y), Valid_Until =
  Valid_From+12M (2026-12-31 -> 2027-12-31), Employer-Rollup = A;
  Shares: Manual 2 / Gesamt 4 (Befund 1 bestaetigt: Owner-Zeile implizit,
  Manual-Ziel != Record-Owner -> Zeile ueberlebt); Idempotenz: Result-Flip
  -> Count bleibt 2. Never-Kurs E2 -> Valid_Until LEER.
- AC3 GRUEN live: Nachbuchung T3/C1 -> 2 neue E1-Zeilen (X,Y, +12M),
  alte E2/X-Zeile (LEER) unveraendert, (C1,X) Count 2 mit unterschiedlichen
  Attendance-Urspruengen; Fixture-Artefakt: gleicher Tag -> Valid_From
  identisch.
- AC4 ROT — DEFECT (Bug-Ticket folgt): Rollup C1 = B ✓, Entzug fuer den
  GEWAECHSELten korrekt (Meerwais-Zeilen 0, CLI-Zeilen 3), ABER Kollateral:
  C2 (UNGEWECHSELT, bleibt auf A) verlor alle 3 Manual-Shares auf Meerwais
  (3 -> 0) ohne Neuerstellung. Mechanik (Code EmployerChangeReconcileBatch):
  oldAccountIds sammelt Arbeitgeber aus ALLEN Chunk-Zeilen (~Z.68-72),
  Share-SOQL ParentId IN qualIds = GESAMTER Chunk + UserOrGroupId IN
  oldOwnerIds (~Z.114-121), keepUserPairs schuetzt nur Drift-Zeilen.
  Prod-Impact: ein Employer-Change entzieht JEDEM im Chunk vorkommenden
  Account-Owner die Manual-Shares UBER alle Chunk-Qualifikationen (200er-
  Chunk), neu angelegt wird nur fuer Drift-Zeilen. Test-Luecke: testAC4-
  Fixtur Single-Account. Fix-Richtung: oldAccountIds + Share-SOQL auf
  Drift-Zeilen scopen (newAccountByQual.keySet()); Regression: 2 Kontakte
  gleiches Konto, einer driftet -> Share des anderen muss ueberleben.
- Addendum GRUEN: Korrektur+Stempel (s.o.); Migrations-Naht: User-Insert
  mit Is_Migrated=true -> Guard BLOCKED ('system-managed and cannot be set
  by users') — Seam-Integritaet staerker als designt (nur System-Pfad);
  Grant-Skip fuer migrierte Zeilen = Dev-Test testMigrated_seam.
- Negativ-Zugriff: SCRUM578_TesterAccessTest 4/4 Pass 100 % (ohne PS: alle
  3 Objekte geschlossen; Trainer: Attendance edit + Qualification KEIN
  Object; Viewer: Qualifikation read + Attendance-OBJEKT geschlossen;
  Mgmt: Korrektur-Edit + Qualifikation read).
- E2E: 'Results closed' auf Termin-Record 1/1 (17 s); Tabs org-seitig
  belegt (TabDefinition 2 Zeilen, 574-Praezedenz).
- Dev-Suite 13/13: Architect-Evidenz 25249 (56 Zeilen all Pass, Fenster
  21:39:30Z-21:51:02Z) — nicht neu gelaufen (Haus: keine Re-Runs von
  verifizierten Schlüssen).
- Befunde diese Runde: Share-Objekt = Qualification__Share, Parent-Feld =
  ParentId (NICHT QualificationId/Qualification__c — Describe bewies es);
  Scalar-Subquery im WHERE griff auch in mein Python-Probe (Haus-Pitfall
  bekannt, erneut bestaetigt); Rerun-Hazard: geschlossene Termine blocken
  Neu-Inserts ohne Grund -> Skripte auf Record-Reuse umbauen.

## AC4 RE-TEST 31.12. 23:40 (Tester) — GRUEN, SCRUM-583 geschlossen
- Fix b70050c (Head 91f9561) live gegen die Property aus 25255/25256
  getestet: frische Kontakte D + E auf Account A (Fixtur-Bestand C2 bleibt
  unangetastet — verschmutzt, der fixed Batch stellt Verlorenes nicht wieder
  her, er managt nur Drift-Zeilen).
- Vorher: D/E je 2 Qualifikationen (X,Y auf E1, offener Termin T3) + je
  2 Manual-Shares auf den A-Owner (Meerwais).
- D wandert nach B; Batch manuell. Nachher (Python-Assert):
  D: Rollup = B, Meerwais-Zeilen 0 (Entzug ✓), CLI-Zeilen 2 (neuer Owner,
  Befund-1-Merge weil Manual-Ziel == Record-Owner);
  E: Rollup = A, Manual->Meerwais = 2 INTAKT (Kollateralschaden behoben —
  unter altem Code: 0), Gesamt 4 (2 Manual + 2 implizite Owner-Zeilen).
- AC4_RETEST_OK: True. Unit-Regression testAC4_kollateralschadenUnbeteiligterKontakt:
  Architect-Evidenz (4x Pass, 60 Zeilen all Pass, CI Run 53047460777 am Head).
- Skript: tests/e2e/scr578-e2e-ac4-retest.apex (idempotent, Commit 6fe66ef).
- Uebrige ACs: Evidenz gilt fort — das Fix-Delta (8723b1a..91f9561)
  toucht nur EmployerChangeReconcileBatch.execute + Testklasse + Notizen;
  AC1/AC2/AC3/Addendum-Pfade sind vom Batch nicht betroffen.

## Haus-Regeln (uebernommen)
- NoTestRun-Deploy + separater Lauf fuer Testklassen-Iteration.
- OWD gewaehrt KEINE Objekt-Permission ohne PS (577-Befund, Item 9 im Skill).