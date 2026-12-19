// SCRUM-542 E2E-Fixtures — idempotent re-seed (full reset each run).
// Run: sf apex run -f tests/e2e/scr542-seed.apex --target-org Test-Org
// ACHTUNG (seit Umstellung auf Type, 19.12.): anonyme Ausführung als CLI-Benutzer
// scheitert am FLS-Blindfleck auf Task.Type (Compile-Fehler). Ausführen als Benutzer
// mit Task.Type-Rechten oder nach FLS-Freigabe (Architect-Entscheidung) — siehe Ticket.
// Fixtures (LastName prefix AAA- sorts onto list-view page 1 — measured SCRUM-541):
//   AAA-SCRUM-542-ONE        1 missed call -> streak 1 (AC1)
//   AAA-SCRUM-542-MARKED     3 missed calls  -> streak 3, marker true (AC2/AC5/AC8)
//   AAA-SCRUM-542-RESETCALL  3 missed + 1 completed call -> streak 0 (AC3)
//   AAA-SCRUM-542-RESETMAIL  3 missed + 1 completed email task -> streak 0 (AC4)
//   AAA-SCRUM-542-CLEAN      no activities -> streak null, not in list view (AC5 negative)
List<Task> oldTasks = [SELECT Id FROM Task WHERE WhoId IN (SELECT Id FROM Contact WHERE LastName LIKE 'AAA-SCRUM-542-%')];
if (!oldTasks.isEmpty()) { delete oldTasks; }
List<Contact> old = [SELECT Id FROM Contact WHERE LastName LIKE 'AAA-SCRUM-542-%'];
if (!old.isEmpty()) { delete old; }

Id accId = [SELECT Id FROM Account ORDER BY CreatedDate LIMIT 1].Id;

List<Contact> cs = new List<Contact>{
    new Contact(LastName = 'AAA-SCRUM-542-ONE', AccountId = accId, Email = 'one542@example.com'),
    new Contact(LastName = 'AAA-SCRUM-542-MARKED', AccountId = accId, Email = 'marked542@example.com'),
    new Contact(LastName = 'AAA-SCRUM-542-RESETCALL', AccountId = accId, Email = 'resetcall542@example.com'),
    new Contact(LastName = 'AAA-SCRUM-542-RESETMAIL', AccountId = accId, Email = 'resetmail542@example.com'),
    new Contact(LastName = 'AAA-SCRUM-542-CLEAN', AccountId = accId, Email = 'clean542@example.com')
};
insert cs;
Map<String, Id> byName = new Map<String, Id>();
for (Contact c : cs) { byName.put(c.LastName, c.Id); }

List<Task> tasks = new List<Task>();
// ONE: a single missed call (AC1 — streak 1)
tasks.add(new Task(WhoId = byName.get('AAA-SCRUM-542-ONE'), Type = 'Call', Status = 'Not Started', ActivityDate = Date.today()));
// MARKED: three missed calls (Type 'Call', Status != Completed, today)
for (Integer i = 0; i < 3; i++) {
    tasks.add(new Task(WhoId = byName.get('AAA-SCRUM-542-MARKED'), Type = 'Call', Status = 'Not Started', ActivityDate = Date.today()));
}
// RESETCALL: three missed, then one completed call (net streak 0)
for (Integer i = 0; i < 3; i++) {
    tasks.add(new Task(WhoId = byName.get('AAA-SCRUM-542-RESETCALL'), Type = 'Call', Status = 'Not Started', ActivityDate = Date.today()));
}
tasks.add(new Task(WhoId = byName.get('AAA-SCRUM-542-RESETCALL'), Type = 'Call', Status = 'Completed', ActivityDate = Date.today()));
// RESETMAIL: three missed, then one completed Email task (net streak 0)
for (Integer i = 0; i < 3; i++) {
    tasks.add(new Task(WhoId = byName.get('AAA-SCRUM-542-RESETMAIL'), Type = 'Call', Status = 'Not Started', ActivityDate = Date.today()));
}
tasks.add(new Task(WhoId = byName.get('AAA-SCRUM-542-RESETMAIL'), Type = 'Email', Status = 'Completed', ActivityDate = Date.today()));
insert tasks;

// Read-back (evidence for the report, not an assertion):
for (Contact c : [SELECT Id, LastName, Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c FROM Contact WHERE LastName LIKE 'AAA-SCRUM-542-%' ORDER BY LastName]) {
    System.debug('SEED542 ' + c.LastName + ' streak=' + c.Missed_Call_Streak__c + ' date=' + c.Last_Missed_Call_Date__c + ' marker=' + c.Try_Another_Channel__c);
}