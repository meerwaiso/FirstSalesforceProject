// SCRUM-584 E2E RE-TEST (Tester) -- Owner-Wechsel bei gleichem Account
// (Stable-Pfad des Fixes 701d7f2: Manual-Shares werden zum Pruefzeitpunkt
// gegen den AKTUELLEN Kontoeigentuemmer geprueft und bei Abweichung
// umgehaengt).
// Voraussetzung aus dem 578-Lauf: Account A Owner = Meerwais; Kontakt E
// (auf A) hat 2 Qualifikationen + 2 Manual-Shares auf den A-Owner; Kontakt D
// liegt auf B (Owner = CLI, Shares bereits CLI).
// Erwartung nach Owner-Wechsel (A: Meerwais -> CLI) + Batch:
//   E: Manual-Zeilen Meerwais = 0, Zeilen CLI >= 2 (Befund-1-Merge, weil
//      Manual-Ziel == Record-Owner), Employer-Rollup BLEIBT A (kein
//      Employer-Drift -- reiner Owner-Wechsel).
//   D: unangetastet (B-Owner = CLI, keine Abweichung).
// Unter dem alten Code: E-Shares blieben auf Meerwais (Stable-Zeilen wurden
// nicht geprueft) -- der Bug.

Id cliUser = UserInfo.getUserId();
Account a = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
Account b = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma B' LIMIT 1];
Id meerwais = '005WU000017tBhRYAU';
System.debug('584_OWNER_VOR|A=' + a.OwnerId + '|B=' + b.OwnerId);

Id eId = [SELECT Id FROM Contact WHERE LastName = 'Scr578E' LIMIT 1].Id;
Id dId = [SELECT Id FROM Contact WHERE LastName = 'Scr578D' LIMIT 1].Id;

// Snapshot VOR: Quals + Share-Zeilen je Kontakt
for (String ln : new List<String>{'E', 'D'}) {
    Id cid = ln == 'E' ? eId : dId;
    List<Qualification__c> qs = [SELECT Id, Employer_Account__c FROM Qualification__c WHERE Contact__c = :cid];
    List<Id> qids = new List<Id>();
    for (Qualification__c q : qs) qids.add(q.Id);
    Integer meerwaisZeilen = 0;
    Integer cliZeilen = 0;
    if (!qids.isEmpty()) {
        for (Qualification__Share s : [SELECT UserOrGroupId, RowCause FROM Qualification__Share
                                       WHERE ParentId IN :qids]) {
            if (s.UserOrGroupId == meerwais) meerwaisZeilen++;
            if (s.UserOrGroupId == cliUser) cliZeilen++;
        }
    }
    System.debug('584_VOR|' + ln + '|QUALS=' + qs.size() + '|MEERWAIS=' + meerwaisZeilen + '|CLI=' + cliZeilen);
}

// Owner-Wechsel bei gleichem Account: A von Meerwais auf CLI
if (a.OwnerId != cliUser) {
    update new Account(Id = a.Id, OwnerId = cliUser);
}
System.debug('584_OWNER_GEAENDERT|A_auf_CLI');

// Batch manuell (Scheduler ist nicht gescheduled -- Release-Org-Step)
Database.executeBatch(new EmployerChangeReconcileBatch());
System.debug('BATCH584_RETEST_ENQUEUED');
System.debug('DONE584_RETEST_TEIL1');