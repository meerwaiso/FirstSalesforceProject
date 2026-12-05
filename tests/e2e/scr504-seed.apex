// [SCRUM-504][tester] E2E-Seed (idempotent): loescht vorhandene TEST-504-E2E-Fixtures,
// legt sie neu an + 501-Event-Konto fuer AC9. Laeuft als CLI-User => OwnerId = UI-Session-User.
// Kinder vor Eltern. Test-Artefakt (nicht deployt — liegt ausserhalb force-app/).
User me = [SELECT Id FROM User WHERE Username = 'devops-agent@cline.test' LIMIT 1];
List<Account> foreign = [SELECT Id FROM Account WHERE Name = 'TEST-504-E2E-FOREIGN'];
for (Account a : foreign) { a.OwnerId = me.Id; }
if (!foreign.isEmpty()) { update foreign; }
List<Event> oldEvts = [SELECT Id FROM Event WHERE WhatId IN
    (SELECT Id FROM Account WHERE Name LIKE 'TEST-504-E2E%')];
if (!oldEvts.isEmpty()) { delete oldEvts; }
List<Account> oldAccs = [SELECT Id FROM Account WHERE Name LIKE 'TEST-504-E2E%'];
if (!oldAccs.isEmpty()) { delete oldAccs; }

List<Account> fixtures = new List<Account>();
Date t = Date.today();
fixtures.add(new Account(Name = 'TEST-504-E2E-NEVER'));
fixtures.add(new Account(Name = 'TEST-504-E2E-D120', Last_Contact_Date__c = t.addDays(-120)));
fixtures.add(new Account(Name = 'TEST-504-E2E-D95',  Last_Contact_Date__c = t.addDays(-95)));
fixtures.add(new Account(Name = 'TEST-504-E2E-D91',  Last_Contact_Date__c = t.addDays(-91)));
fixtures.add(new Account(Name = 'TEST-504-E2E-D90',  Last_Contact_Date__c = t.addDays(-90)));
fixtures.add(new Account(Name = 'TEST-504-E2E-INACT', Is_Inactive__c = true));
fixtures.add(new Account(Name = 'TEST-504-E2E-CHAN', Last_Contact_Date__c = t.addDays(-100),
                         Last_Contact_Channel__c = 'Email', Last_Contact_By__c = 'Tester Seed Name'));
insert fixtures;

User other = [SELECT Id FROM User WHERE Username = 'meerwais.osmani@resourceful-bear-6f1u4j.com' LIMIT 1];
insert new Account(Name = 'TEST-504-E2E-FOREIGN', OwnerId = other.Id);

Account big = new Account(Name = 'TEST-504-E2E-BIG-501');
insert big;
List<Event> evts = new List<Event>();
DateTime startDt = DateTime.newInstance(t.addDays(-91), Time.newInstance(0, 0, 0, 0));
DateTime endDt = startDt.addHours(1);
for (Integer i = 0; i < 501; i++) {
    evts.add(new Event(WhatId = big.Id, Subject = 'AC9 meeting ' + i,
                       ActivityDate = t.addDays(-91), ActivityDateTime = startDt,
                       EndDateTime = endDt, DurationInMinutes = 60));
}
insert evts;
System.debug('SEED_DONE fixtures=' + (fixtures.size() + 2) + ' events=' + evts.size());