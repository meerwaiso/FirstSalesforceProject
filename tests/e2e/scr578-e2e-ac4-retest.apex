// SCRUM-578 AC4 RE-TEST (Tester) -- frische Kontakte D + E auf Account A.
// Property (Re-Test-Frame 25255/25256): Drift-Zeile haengt um UND der
// Share eines unbeteiligten Kontakts bleibt intakt.
// Fixtur-Verschmutzung dokumentiert (C2-Shares weg; der fixed Batch stellt
// Verlorenes nicht wieder her -- er managt nur Drift-Zeilen): dieser Lauf
// nutzt ausschliesslich frische Kontakte.

Id cliUser = UserInfo.getUserId();
Account a = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
Account b = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma B' LIMIT 1];
System.debug('RETEST_OWNER|A=' + a.OwnerId + '|B=' + b.OwnerId);

// Kurs E1 + OFFENER Termin (T1/T2 sind aus dem Defekt-Lauf geschlossen)
Course__c e1 = [SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM578 E1 Kurs' LIMIT 1];
Id t3 = null;
for (Course_Date__c d : [SELECT Id, Results_Closed__c FROM Course_Date__c WHERE Course__c = :e1.Id]) {
    if (d.Results_Closed__c != true) { t3 = d.Id; break; }
}
System.debug('RETEST_T3|' + t3);

// Kontakte D + E auf A (idempotent)
Map<String, Id> kIds = new Map<String, Id>();
for (String ln : new List<String>{'Scr578D', 'Scr578E'}) {
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, LastName FROM Contact WHERE AccountId = :a.Id]) {
        if (cand.LastName == ln) { vorhanden = cand; break; }
    }
    if (vorhanden == null) {
        vorhanden = new Contact(LastName = ln, FirstName = 'Person' + ln, AccountId = a.Id,
            Email = ln.toLowerCase() + '@example.invalid');
        insert vorhanden;
    }
    kIds.put(ln, vorhanden.Id);
}

// Grants: D + E Passed auf T3 (offener Termin; CLI = Trainer + Owner-Pfad)
for (String ln : new List<String>{'Scr578D', 'Scr578E'}) {
    List<Course_Attendance__c> att = [SELECT Id FROM Course_Attendance__c
        WHERE Course_Date__c = :t3 AND Contact__c = :kIds.get(ln) AND Result__c = 'Passed' LIMIT 1];
    if (att.isEmpty()) {
        insert new Course_Attendance__c(Course_Date__c = t3, Contact__c = kIds.get(ln),
            Attended__c = true, Result__c = 'Passed');
    }
}

// Vorher-Snapshot: Qualifikationen + Manual-Shares von D und E
for (String ln : new List<String>{'Scr578D', 'Scr578E'}) {
    List<Qualification__c> qs = [SELECT Id, Employer_Account__c FROM Qualification__c WHERE Contact__c = :kIds.get(ln)];
    List<Id> qids = new List<Id>();
    for (Qualification__c q : qs) qids.add(q.Id);
    Integer manual = 0;
    Integer manualZielAOwner = 0;
    if (!qids.isEmpty()) {
        for (Qualification__Share s : [SELECT UserOrGroupId, RowCause FROM Qualification__Share
                                       WHERE ParentId IN :qids]) {
            if (s.RowCause == 'Manual') {
                manual++;
                if (s.UserOrGroupId == a.OwnerId) manualZielAOwner++;
            }
        }
    }
    System.debug('VOR|' + ln + '|QUALS=' + qs.size() + '|MANUAL=' + manual + '|MANUAL_A_OWNER=' + manualZielAOwner);
}

// D wandert nach B (Drift); E bleibt auf A (unbeteiligt)
Contact drec = [SELECT Id, AccountId FROM Contact WHERE Id = :kIds.get('Scr578D')];
if (drec.AccountId != b.Id) {
    drec.AccountId = b.Id;
    update drec;
}
System.debug('RETEST_D_NACH_B|gesetzt');

// Batch manuell (Scheduler nicht gescheduled -- Release-Org-Step)
Database.executeBatch(new EmployerChangeReconcileBatch());
System.debug('BATCH578_RETEST_ENQUEUED');
System.debug('DONE578_RETEST_TEIL1');