// SCRUM-587 E2E-Cleanup (Tester): Fixture-Retouren + deren Reminder-Tasks
// loeschen (Kinder vor Eltern). Nach dem letzten gruenen Lauf einmal ausfuehren.
Account acc = [SELECT Id FROM Account WHERE Name = 'TEST-564 E2E Kunde' LIMIT 1];
Account acc3 = [SELECT Id FROM Account WHERE Name = 'Kunde E566E2E' LIMIT 1];
List<Device_Return__c> old = [SELECT Id FROM Device_Return__c
    WHERE Account__c = :acc.Id OR Account__c = :acc3.Id];
if (!old.isEmpty()) {
    List<Task> t = [SELECT Id FROM Task WHERE WhatId IN :old];
    if (!t.isEmpty()) delete t;
    delete old;
}
System.debug('CLEANED ' + old.size());