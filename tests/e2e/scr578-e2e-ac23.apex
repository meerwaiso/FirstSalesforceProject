// SCRUM-578 E2E AC2 (Never-Expires) + AC3 (Nachbuchung/Historie) (Tester).
// Laeuft NACH dem Seed. Output-Zeilen mit PREFIX| fuer Python-Asserts.

Course__c e1 = [SELECT Id, Qualification_Valid_Months__c FROM Course__c
                WHERE Title__c = 'TEST-SCRUM578 E1 Kurs' LIMIT 1];
Course__c e2 = [SELECT Id FROM Course__c
                WHERE Title__c = 'TEST-SCRUM578 E2 Never Kurs' LIMIT 1];
Id t2 = null;
Id t3 = null;
for (Course_Date__c d : [SELECT Id, Date__c, Course__c FROM Course_Date__c
                         WHERE Course__c IN :new List<Id>{e1.Id, e2.Id}]) {
    if (d.Course__c == e2.Id && d.Date__c == Date.today().addDays(2)) t2 = d.Id;
    if (d.Course__c == e1.Id && d.Date__c == Date.today().addDays(3)) t3 = d.Id;
}
Id c1 = [SELECT Id FROM Contact WHERE LastName = 'Scr578A' LIMIT 1].Id;
Id prodX = [SELECT Id FROM Product2 WHERE Name = 'TEST-SCRUM578 Modell X' LIMIT 1].Id;

// --- AC2: Never-Kurs -> Passed auf T2 (E2) -> 1 Qualifikation, Valid_Until LEER ---
List<Course_Attendance__c> attT2 = [SELECT Id FROM Course_Attendance__c
    WHERE Course_Date__c = :t2 AND Contact__c = :c1 AND Result__c = 'Passed' AND Attended__c = true LIMIT 1];
if (attT2.isEmpty()) {
    insert new Course_Attendance__c(Course_Date__c = t2, Contact__c = c1,
        Attended__c = true, Result__c = 'Passed');
}
List<Qualification__c> everQ = [SELECT Id, Device_Model__c, Course__c, Valid_From__c, Valid_Until__c,
    Employer_Account__c, Attendance__c FROM Qualification__c WHERE Contact__c = :c1];
for (Qualification__c q : everQ) {
    System.debug('Q_EVER|' + q.Id + '|' + q.Device_Model__c + '|' + q.Course__c + '|' + q.Valid_From__c + '|'
        + (q.Valid_Until__c == null ? 'LEER' : String.valueOf(q.Valid_Until__c)) + '|' + q.Employer_Account__c);
}
System.debug('Q_EVER_COUNT|' + everQ.size());

// --- AC3: Nachbuchung auf T3 (E1, 12 Monate) -> 2 neue Zeilen, alte bleibt ---
List<Course_Attendance__c> attT3 = [SELECT Id FROM Course_Attendance__c
    WHERE Course_Date__c = :t3 AND Contact__c = :c1 AND Result__c = 'Passed' AND Attended__c = true LIMIT 1];
if (attT3.isEmpty()) {
    insert new Course_Attendance__c(Course_Date__c = t3, Contact__c = c1,
        Attended__c = true, Result__c = 'Passed');
}
List<Qualification__c> nachQ = [SELECT Id, Device_Model__c, Course__c, Valid_From__c, Valid_Until__c,
    Employer_Account__c, Attendance__c FROM Qualification__c WHERE Contact__c = :c1 ORDER BY CreatedDate];
for (Qualification__c q : nachQ) {
    System.debug('Q_NACH|' + q.Id + '|' + q.Device_Model__c + '|' + q.Course__c + '|' + q.Valid_From__c + '|'
        + (q.Valid_Until__c == null ? 'LEER' : String.valueOf(q.Valid_Until__c)) + '|' + q.Attendance__c);
}
System.debug('Q_NACH_COUNT|' + nachQ.size());
System.debug('DONE578_AC23');