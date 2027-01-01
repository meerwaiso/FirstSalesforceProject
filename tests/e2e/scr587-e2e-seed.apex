// SCRUM-587 E2E-Seed (Tester). Idempotent: loescht Fixture-Retouren zuerst
// (Kinder vor Eltern: Reminder-Tasks vor Retouren).
// Fixtures: Account 'TEST-564 E2E Kunde' mit DLV-0002 (Lieferung 25.11.2026)
// und DLV-0003 (05.12.2026); Account 'Kunde E566E2E' mit DLV-0004.
Account acc = [SELECT Id FROM Account WHERE Name = 'TEST-564 E2E Kunde' LIMIT 1];
Account acc3 = [SELECT Id FROM Account WHERE Name = 'Kunde E566E2E' LIMIT 1];
Delivered_Device__c dLate = [SELECT Id FROM Delivered_Device__c WHERE Name = 'DLV-0002' LIMIT 1];
Delivered_Device__c dOk = [SELECT Id FROM Delivered_Device__c WHERE Name = 'DLV-0003' LIMIT 1];
Delivered_Device__c d3 = [SELECT Id FROM Delivered_Device__c WHERE Name = 'DLV-0004' LIMIT 1];

List<Device_Return__c> old = [SELECT Id FROM Device_Return__c
    WHERE Account__c = :acc.Id OR Account__c = :acc3.Id];
if (!old.isEmpty()) {
    List<Task> t = [SELECT Id FROM Task WHERE WhatId IN :old];
    if (!t.isEmpty()) delete t;
    delete old;
}

Date today = Date.today();
Device_Return__c r1 = new Device_Return__c(
    Device__c = dOk.Id,
    Reason__c = 'Falsches_Modell',
    Notification_Date__c = today.addDays(-2));
insert r1;
Device_Return__c r2 = new Device_Return__c(
    Device__c = dLate.Id,
    Reason__c = 'Beschaedigt',
    Notification_Date__c = today.addDays(-1));
insert r2;
// r2 bis Wareneingang fortschreiben (System setzt Arrival + Deadline),
// dann Deadline in die Vergangenheit -> Overdue muss positiv sein.
r2.Status__c = 'Eingetroffen';
update r2;
r2.Deadline_At__c = DateTime.newInstance(Date.today().addDays(-1), Time.newInstance(23, 59, 0, 0));
update r2;
Device_Return__c r3 = new Device_Return__c(
    Device__c = d3.Id,
    Reason__c = 'Passt_Nicht',
    Notification_Date__c = today);
insert r3;
r3.Status__c = 'Storniert';
update r3;

System.debug('SEEDED ' + r1.Name + ' ' + r2.Name + ' ' + r3.Name);