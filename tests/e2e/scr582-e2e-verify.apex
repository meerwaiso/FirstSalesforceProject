// SCRUM-582 VERIFY (Tester) -- Comprehensive; laeuft VORHER (Baseline),
// NACHDEM Lauf und nach dem RE-RUN (Identitaet der Zaehler = AC5).
Id mir = UserInfo.getUserId();
Account a = null;
for (Account cand : [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1]) {
    a = cand;
}
// Overview (AC3/AC4)
QualificationOverviewController.Overview ov = QualificationOverviewController.getOverview(a.Id);
System.debug('582_OV|status=' + ov.status);
for (QualificationOverviewController.ModelRow m : ov.models) {
    System.debug('582_OV_MODELL|' + m.modelName + '|head=' + m.headcount + '|gap=' + m.gapFlag);
}
// Migrierte Attendance (AC1) -- Verwaiste-Baseline-Filter (6 Zeilen
// Contact__c=null aus dem Cleanup von Lauf 1, SCRUM-582 notizen).
List<Course_Attendance__c> att = [SELECT Contact__r.Email, Course_Date__r.Date__c,
    Course_Date__r.Course__r.Title__c, Attended__c, Result__c
    FROM Course_Attendance__c WHERE Is_Migrated__c = true AND Contact__c != null
    ORDER BY Course_Date__r.Date__c];
System.debug('582_MIG_ATT|' + att.size());
for (Course_Attendance__c x : att) {
    System.debug('582_ATT|' + x.Contact__r.Email + '|' + x.Course_Date__r.Date__c
        + '|' + x.Course_Date__r.Course__r.Title__c + '|att=' + x.Attended__c
        + '|res=' + x.Result__c);
}
// Migrierte Qualifikationen (AC3/AC4) + Shares in 578er-Form.
// Kurs-Titel im Output: Zeile 1 (Kurs A) vs. Zeile 8 (Kurs B) haben
// gleiche E-Mail + gleiches VU -- der Kurs unterscheidet sie.
List<Qualification__c> mig = [SELECT Contact__r.Email, Device_Model__r.Name, Valid_Until__c,
                              Expiration_Reminded__c, Employer_Account__c,
                              Course__r.Title__c
                              FROM Qualification__c WHERE Is_Migrated__c = true];
System.debug('582_MIG_QUAL|' + mig.size());
for (Qualification__c q : mig) {
    List<Qualification__Share> sh = [SELECT UserOrGroupId, AccessLevel, RowCause
                                     FROM Qualification__Share WHERE ParentId = :q.Id];
    String detail = '';
    for (Qualification__Share s : sh) {
        detail += s.RowCause + '/' + s.AccessLevel + '/' + s.UserOrGroupId + ' ';
    }
    String empA = (q.Employer_Account__c == a.Id) ? 'A' : String.valueOf(q.Employer_Account__c);
    String mdl = (q.Device_Model__r == null) ? '-' : q.Device_Model__r.Name;
    System.debug('582_MIG_Q|' + q.Contact__r.Email + '|' + mdl + '|KURS=' + q.Course__r.Title__c
        + '|VU=' + q.Valid_Until__c
        + '|REM=' + q.Expiration_Reminded__c + '|EMP=' + empA + '|' + detail);
}
// Vom Batch angelegte Kurse/Termine
List<Course__c> ks = [SELECT Id, Title__c FROM Course__c WHERE Title__c LIKE 'SCRUM582 Fixtur Kurs%'];
System.debug('582_KURSE|' + ks.size());
List<Id> kIds = new List<Id>();
for (Course__c k : ks) { kIds.add(k.Id); }
List<Course_Date__c> ts = [SELECT Id, Date__c FROM Course_Date__c WHERE Course__c IN :kIds];
System.debug('582_TERMINE|' + ts.size());
// AC2-Datenpunkt: CLI-Feed-Stand (Prep-Snapshot: 582_FEED_VOR)
Integer feedCli = [SELECT COUNT() FROM FeedItem WHERE ParentId = :mir];
System.debug('582_FEED_CLI|' + feedCli);
System.debug('DONE582_VERIFY');