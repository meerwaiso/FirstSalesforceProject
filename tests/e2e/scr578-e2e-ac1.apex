// SCRUM-578 E2E AC1/Addendum (Tester) -- laeuft NACH dem Seed.
// Persona: CLI-User = zugewiesener Trainer (Trainer__c) UND Course-Owner
// (Program_Owner__c blank -> Fallback OwnerId). Fremd-Pfade sind
// Sharing-vor-Guard (Befund 6, Dev-Tests decken sie ab).
// Output-Zeilen fuer Python-Asserts mit PREFIX|WERT.

Map<String, Id> byKey = new Map<String, Id>();
Course__c e1 = [SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM578 E1 Kurs' LIMIT 1];
Course__c e2 = [SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM578 E2 Never Kurs' LIMIT 1];
for (Course_Date__c d : [SELECT Id, Date__c, Course__c FROM Course_Date__c
                         WHERE Course__c IN :new List<Id>{e1.Id, e2.Id}]) {
    byKey.put(String.valueOf(d.Course__c) + '|' + String.valueOf(d.Date__c), d.Id);
}
Id t1 = byKey.get(e1.Id + '|' + String.valueOf(Date.today().addDays(1)));
Id t2 = byKey.get(e2.Id + '|' + String.valueOf(Date.today().addDays(2)));
Id t3 = byKey.get(e1.Id + '|' + String.valueOf(Date.today().addDays(3)));
Id c1 = [SELECT Id FROM Contact WHERE LastName = 'Scr578A' LIMIT 1].Id;
Id c2 = [SELECT Id FROM Contact WHERE LastName = 'Scr578B' LIMIT 1].Id;
Id c3 = [SELECT Id FROM Contact WHERE LastName = 'Scr578C' LIMIT 1].Id;
Id accA = [SELECT Id FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1].Id;

// --- 1. VR: Passed ohne Attended -> Ablehnung ---
Boolean vrBlocked = false;
String vrMsg = '';
try {
    insert new Course_Attendance__c(Course_Date__c = t2, Contact__c = c3,
        Attended__c = false, Result__c = 'Passed');
} catch (DmlException e) {
    vrBlocked = true;
    vrMsg = e.getMessage();
}
System.debug('VR|' + (vrBlocked ? 'BLOCKED' : 'DURCHGELASSEN') + '|' + vrMsg.substring(0, Math.min(120, vrMsg.length())));

// --- 2. PII-Gate: Contact null -> sauberer Apex-Fehler ---
Boolean piiBlocked = false;
String piiMsg = '';
try {
    insert new Course_Attendance__c(Course_Date__c = t2, Attended__c = true);
} catch (DmlException e) {
    piiBlocked = true;
    piiMsg = e.getMessage();
}
System.debug('PII|' + (piiBlocked ? 'BLOCKED' : 'DURCHGELASSEN') + '|' + piiMsg.substring(0, Math.min(120, piiMsg.length())));

// --- 3. AC1: Erfassung durch zugewiesenen Trainer (vor Close) ---
Id attC2 = null;
List<Course_Attendance__c> vorhanden = [SELECT Id FROM Course_Attendance__c
    WHERE Course_Date__c = :t2 AND Contact__c = :c2 AND Result__c = 'Failed' AND Attended__c = true LIMIT 1];
if (vorhanden.isEmpty()) {
    insert new Course_Attendance__c(Course_Date__c = t2, Contact__c = c2,
        Attended__c = true, Result__c = 'Failed');
    System.debug('AC1_RECORD|GESPEICHERT');
} else {
    attC2 = vorhanden.get(0).Id;
    System.debug('AC1_RECORD|SCHON_VORHANDEN');
}
// --- 3b. AC2-Grant:Passed auf T1 (E1, 12 Monate) fuer C2 ---
List<Course_Attendance__c> attT1 = [SELECT Id FROM Course_Attendance__c
    WHERE Course_Date__c = :t1 AND Contact__c = :c2 AND Result__c = 'Passed' AND Attended__c = true LIMIT 1];
Id attPassed = attT1.isEmpty() ? null : attT1.get(0).Id;
if (attPassed == null) {
    insert new Course_Attendance__c(Course_Date__c = t1, Contact__c = c2,
        Attended__c = true, Result__c = 'Passed');
    attPassed = [SELECT Id FROM Course_Attendance__c
        WHERE Course_Date__c = :t1 AND Contact__c = :c2 AND Result__c = 'Passed' AND Attended__c = true LIMIT 1].Id;
}
System.debug('GRUNDlage_ATT|' + attPassed);

// --- 4. AC2: Qualifikationen + Gueltigkeit + Rollup + Share ---
List<Qualification__c> quals = [SELECT Id, Device_Model__c, Course__c, Valid_From__c, Valid_Until__c,
    Employer_Account__c, Attendance__c FROM Qualification__c WHERE Contact__c = :c2];
System.debug('QUAL_COUNT_C2|' + quals.size());
for (Qualification__c q : quals) {
    System.debug('QUAL|' + q.Device_Model__c + '|' + q.Course__c + '|' + q.Valid_From__c + '|'
        + (q.Valid_Until__c == null ? 'LEER' : String.valueOf(q.Valid_Until__c)) + '|' + q.Employer_Account__c);
}
// Share-Zeilen fuer ALLE C2-Qualifikationen zaehlen (nur Manual, Befund 1):
List<QualificationShare> allShares = [SELECT QualificationId, UserOrGroupId, RowCause FROM QualificationShare
    WHERE QualificationId IN :new List<Id>{[SELECT Id FROM Qualification__c WHERE Contact__c = :c2]}];
Integer manual = 0;
for (QualificationShare s : allShares) {
    if (s.RowCause == 'Manual') manual++;
}
System.debug('SHARE_MANUAL_C2|' + manual + '|GESAMT|' + allShares.size());

// --- 5. Idempotenz: Result-Flip vor Close (Failed -> Passed) laesst den
// Grant-Pfad erneut feuern; Idempotenz ueber (Contact, Device_Model,
// Attendance) haelt die Anzahl. Correction_Reason bleibt dabei LEER
// (Schritt 8 braucht den leeren Grund fuer den Negativ-Test). ---
Course_Attendance__c up = [SELECT Id, Result__c FROM Course_Attendance__c WHERE Id = :attPassed];
up.Result__c = 'Failed';
update up;
up = [SELECT Id, Result__c FROM Course_Attendance__c WHERE Id = :attPassed];
up.Result__c = 'Passed';
update up;
Integer qualNachUpdate = [SELECT COUNT() FROM Qualification__c WHERE Contact__c = :c2];
System.debug('IDEMPOTENZ|' + qualNachUpdate);

// --- 6. Close durch Trainer (CLI) ---
Course_Date__c t1rec = [SELECT Id, Results_Closed__c FROM Course_Date__c WHERE Id = :t1];
t1rec.Results_Closed__c = true;
update t1rec;
System.debug('CLOSE_T1|GESetzt');

// --- 7. Terminal: Reopen muss scheitern ---
Boolean reopenBlocked = false;
String reopenMsg = '';
try {
    update new Course_Date__c(Id = t1, Results_Closed__c = false);
} catch (DmlException e) {
    reopenBlocked = true;
    reopenMsg = e.getMessage();
}
System.debug('TERMINAL_REOPEN|' + (reopenBlocked ? 'BLOCKED' : 'DURCHGELASSEN') + '|' + reopenMsg.substring(0, Math.min(100, reopenMsg.length())));

// --- 8. Korrektur nach Close OHNE Grund -> Fehler (CLI ist Owner-Person) ---
Course_Attendance__c attC2T1 = [SELECT Id, Result__c FROM Course_Attendance__c WHERE Id = :attPassed];
Boolean reasonBlocked = false;
String reasonMsg = '';
try {
    attC2T1.Result__c = 'Failed'; // ohne Correction_Reason
    update attC2T1;
} catch (DmlException e) {
    reasonBlocked = true;
    reasonMsg = e.getMessage();
}
System.debug('KORREKTUR_OHNE_GRUND|' + (reasonBlocked ? 'BLOCKED' : 'DURCHGELASSEN') + '|' + reasonMsg.substring(0, Math.min(100, reasonMsg.length())));

// --- 9. Korrektur nach Close MIT Grund -> gespeichert + Stempel ---
attC2T1 = [SELECT Id, Result__c, Correction_Reason__c FROM Course_Attendance__c WHERE Id = :attPassed];
attC2T1.Result__c = 'Failed';
attC2T1.Correction_Reason__c = 'Tester-E2E: Ergebnis korrigiert (Live-Nachweis Addendum)';
update attC2T1;
Course_Attendance__c stampCheck = [SELECT Result__c, Corrected_By__c, Corrected_At__c,
    Correction_Reason__c FROM Course_Attendance__c WHERE Id = :attPassed];
System.debug('KORREKTUR_MIT_GRUND|' + stampCheck.Result__c + '|'
    + (stampCheck.Corrected_By__c == null ? 'KEIN_STEMPEL' : 'STEMPEL_GESETZT') + '|'
    + (stampCheck.Corrected_At__c == null ? 'KEIN_STEMPEL' : 'STEMPEL_GESETZT'));

// --- 10. Delete-Reject: Failed-Attendance OHNE Child (Befund 5) auf T2 ---
List<Course_Attendance__c> failedOhneGrant = [SELECT Id FROM Course_Attendance__c
    WHERE Course_Date__c = :t2 AND Contact__c = :c1 AND Result__c = 'Failed' AND Attended__c = true LIMIT 1];
Id attDelete = null;
if (failedOhneGrant.isEmpty()) {
    Course_Attendance__c neuAtt = new Course_Attendance__c(Course_Date__c = t2, Contact__c = c1,
        Attended__c = true, Result__c = 'Failed');
    insert neuAtt;
    attDelete = [SELECT Id FROM Course_Attendance__c
        WHERE Course_Date__c = :t2 AND Contact__c = :c1 AND Result__c = 'Failed' AND Attended__c = true LIMIT 1].Id;
} else {
    attDelete = failedOhneGrant.get(0).Id;
}
Boolean deleteBlocked = false;
String deleteMsg = '';
try {
    delete new List<Id>{attDelete};
} catch (DmlException e) {
    deleteBlocked = true;
    deleteMsg = e.getMessage();
}
System.debug('DELETE_REJECT|' + (deleteBlocked ? 'BLOCKED' : 'DURCHGELASSEN') + '|' + deleteMsg.substring(0, Math.min(100, deleteMsg.length())));

// --- 11. Migrations-Naht: Is_Migrated=true beim Insert -> KEIN Grant ---
List<Course_Attendance__c> migVorhanden = [SELECT Id FROM Course_Attendance__c
    WHERE Course_Date__c = :t3 AND Contact__c = :c3 AND Is_Migrated__c = true LIMIT 1];
if (migVorhanden.isEmpty()) {
    insert new Course_Attendance__c(Course_Date__c = t3, Contact__c = c3,
        Attended__c = true, Result__c = 'Passed', Is_Migrated__c = true);
}
Integer qualC3 = [SELECT COUNT() FROM Qualification__c WHERE Contact__c = :c3];
System.debug('MIGRATION_SEAM|QUAL_C3=' + qualC3);
System.debug('DONE578_AC1');