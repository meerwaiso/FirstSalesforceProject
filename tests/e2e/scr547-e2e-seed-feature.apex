// [SCRUM-547] Feature-Seed: Plan B + 3 Mappings + 6 Fixture-Accounts mit Arbeit.
// Mappings: 998 -> Meerwais ( Stellvertretung-Szenario, Meerwais abwesend),
//           997 -> RepA1 (Normal/Exclusion/Key-Accounts),
//           996 -> RepB1 (Fehler-Szenario, RepB1 abwesend OHNE Deputy).
// Owner-Logik: Seed laeuft als CLI-User (devops-agent) = Alt-Owner;
//              F998 + seine Arbeit vorgaengt auf RepA1, damit der
//              Stellvertreter-Umzug (nach devops) sichtbar ist.
User meerwais = [SELECT Id FROM User WHERE Id = '005WU000017tBhRYAU'];
User repA1   = [SELECT Id FROM User WHERE Id = '005WU00001BoXOXYA3'];
User repB1   = [SELECT Id FROM User WHERE Id = '005WU00001BoXQ9YAN'];

SalesRegionRealignment__c p = new SalesRegionRealignment__c(Effective_Date__c = Date.today());
insert p;
insert new Realignment_Mapping__c(Realignment__c = p.Id, Region_Name__c = 'TEST-SCRUM547-Stellv',
  Postal_Prefixes__c = '998', Target_Owner__c = meerwais.Id);
insert new Realignment_Mapping__c(Realignment__c = p.Id, Region_Name__c = 'TEST-SCRUM547-Normal',
  Postal_Prefixes__c = '997', Target_Owner__c = repA1.Id);
insert new Realignment_Mapping__c(Realignment__c = p.Id, Region_Name__c = 'TEST-SCRUM547-Fehler',
  Postal_Prefixes__c = '996', Target_Owner__c = repB1.Id);
System.debug('SCR547-PLAN-B ' + p.Id);

List<Account> accs = new List<Account>{
  new Account(Name = 'TEST-SCRUM547-F998', BillingPostalCode = '99800001', OwnerId = repA1.Id),
  new Account(Name = 'TEST-SCRUM547-F997A', BillingPostalCode = '99700001'),
  new Account(Name = 'TEST-SCRUM547-F997B', BillingPostalCode = '99700002'),
  new Account(Name = 'TEST-SCRUM547-F997C', BillingPostalCode = '99700003', Is_Key_Account__c = true),
  new Account(Name = 'TEST-SCRUM547-F997D', BillingPostalCode = '99700004', Is_Key_Account__c = true),
  new Account(Name = 'TEST-SCRUM547-F996', BillingPostalCode = '99600001')
};
Database.insert(accs, false);
for (Account a : [SELECT Id, Name, OwnerId FROM Account WHERE Name LIKE 'TEST-SCRUM547-F9%']) {
  System.debug('SCR547-FACC ' + a.Name + ' ' + a.Id + ' owner=' + a.OwnerId);
}

// Arbeit: F998 (offen, auf RepA1), F997A (offen+geschlossen), F997B (offen),
// F997C (offen), F996 (offen). Geschlossene Cases: VR 434/442 (Ursache+Score_5).
Map<String, Id> byName = new Map<String, Id>();
for (Account a : [SELECT Id, Name FROM Account WHERE Name LIKE 'TEST-SCRUM547-F9%']) byName.put(a.Name, a.Id);

List<Opportunity> opps = new List<Opportunity>{
  new Opportunity(Name = 'TEST-SCRUM547-FOpen998', AccountId = byName.get('TEST-SCRUM547-F998'),
    StageName = 'Prospecting', Amount = 998, CloseDate = Date.today().addDays(30), OwnerId = repA1.Id),
  new Opportunity(Name = 'TEST-SCRUM547-FOpen997A', AccountId = byName.get('TEST-SCRUM547-F997A'),
    StageName = 'Prospecting', Amount = 997, CloseDate = Date.today().addDays(30)),
  new Opportunity(Name = 'TEST-SCRUM547-FClosed997A', AccountId = byName.get('TEST-SCRUM547-F997A'),
    StageName = 'Closed Won', Amount = 500, CloseDate = Date.today().addDays(-10)),
  new Opportunity(Name = 'TEST-SCRUM547-FOpen997B', AccountId = byName.get('TEST-SCRUM547-F997B'),
    StageName = 'Prospecting', Amount = 100, CloseDate = Date.today().addDays(30)),
  new Opportunity(Name = 'TEST-SCRUM547-FOpen997C', AccountId = byName.get('TEST-SCRUM547-F997C'),
    StageName = 'Prospecting', Amount = 200, CloseDate = Date.today().addDays(30)),
  new Opportunity(Name = 'TEST-SCRUM547-FOpen996', AccountId = byName.get('TEST-SCRUM547-F996'),
    StageName = 'Prospecting', Amount = 300, CloseDate = Date.today().addDays(30))
};
List<Case> cases = new List<Case>{
  new Case(Origin = 'Web', Subject = 'TEST-SCRUM547-FOpenCase997A', Status = 'New',
    AccountId = byName.get('TEST-SCRUM547-F997A')),
  new Case(Origin = 'Web', Subject = 'TEST-SCRUM547-FClosedCase997A', Status = 'Closed',
    AccountId = byName.get('TEST-SCRUM547-F997A'),
    Ursache__c = 'TechnischerFehler', Customer_Satisfaction__c = 'Score_5')
};
List<Task> tasks = new List<Task>{
  new Task(WhatId = byName.get('TEST-SCRUM547-F998'), Subject = 'TEST-SCRUM547-FTask998',
    Status = 'Not Started', ActivityDate = Date.today().addDays(7), OwnerId = repA1.Id),
  new Task(WhatId = byName.get('TEST-SCRUM547-F997A'), Subject = 'TEST-SCRUM547-FTask997A',
    Status = 'Not Started', ActivityDate = Date.today().addDays(7))
};
Database.insert(opps, false);
Database.insert(cases, false);
Database.insert(tasks, false);
System.debug('SCR547-FEATURE-SEED done opps=' + opps.size() + ' cases=' + cases.size() + ' tasks=' + tasks.size());
