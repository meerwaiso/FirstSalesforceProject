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

## Haus-Regeln (uebernommen)
- NoTestRun-Deploy + separater Lauf fuer Testklassen-Iteration.
- OWD gewaehrt KEINE Objekt-Permission ohne PS (577-Befund, Item 9 im Skill).