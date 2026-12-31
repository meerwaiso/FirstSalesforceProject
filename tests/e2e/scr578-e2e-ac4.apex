// SCRUM-578 E2E AC4 (Employer-Change) (Tester) -- Teil 1: Vorher-Snapshot
// + Kontaktwechsel + Batch manuell (Scheduler ist NICHT gescheduled,
// Release-Org-Step). Teil 2 (Nachher-Share/Rollup) ist ein Python-Polling,
// weil der Batch asynchron laeuft.
Id c1 = [SELECT Id FROM Contact WHERE LastName = 'Scr578A' LIMIT 1].Id;
Account a = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
Account b = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma B' LIMIT 1];
System.debug('ACC_OWNER|A=' + a.OwnerId + '|B=' + b.OwnerId);

// Vorher-Snapshot: Qualifikationen + Shares von C1
List<Qualification__c> vorQ = [SELECT Id, Employer_Account__c FROM Qualification__c WHERE Contact__c = :c1];
System.debug('Q_VOR_COUNT|' + vorQ.size());
List<QualificationShare> vorS = [SELECT QualificationId, UserOrGroupId, RowCause FROM QualificationShare
    WHERE QualificationId IN :new List<Id>{[SELECT Id FROM Qualification__c WHERE Contact__c = :c1]}];
Integer manualVor = 0;
Integer manualVorZielA = 0;
for (QualificationShare s : vorS) {
    if (s.RowCause == 'Manual') {
        manualVor++;
        if (s.UserOrGroupId == a.OwnerId) manualVorZielA++;
    }
}
System.debug('SHARE_VOR|MANUAL=' + manualVor + '|MANUAL_ZIEL_A_OWNER=' + manualVorZielA + '|GESAMT=' + vorS.size());

// --- Kontaktwechsel: C1 von A nach B ---
Contact c1rec = [SELECT Id, AccountId FROM Contact WHERE Id = :c1];
if (c1rec.AccountId != b.Id) {
    c1rec.AccountId = b.Id;
    update c1rec;
    System.debug('KONTAKT_GEWECHSELT|C1_nach_B');
} else {
    System.debug('KONTAKT_GEWECHSELT|SCHON_AUF_B');
}

// --- Batch manuell (asynchron) ---
Database.executeBatch(new EmployerChangeReconcileBatch());
System.debug('BATCH578_ENQUEUED');
System.debug('DONE578_AC4_TEIL1');