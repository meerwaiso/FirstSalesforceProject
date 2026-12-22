// [SCRUM-547] E2E-Seed-Slice: Accounts @@S@@..@@E@@ (Test-Org, Fixture TEST-SCRUM547-K****)
// slices of 250 (CPU headroom in anon Apex); children only in slice 1 (K0001-K0050).
List<Account> accs = new List<Account>();
for (Integer i = @@S@@; i <= @@E@@; i++) {
  String serial = String.valueOf(i);
  while (serial.length() < 4) serial = '0' + serial;
  accs.add(new Account(
    Name = 'TEST-SCRUM547-K' + serial,
    BillingPostalCode = '999' + serial));
}
Database.SaveResult[] sr = Database.insert(accs, false);
Integer ok = 0;
for (Database.SaveResult r : sr) { if (r.isSuccess()) ok++; }
System.debug('SCR547-SEED-SLICE @@S@@-@@E@@ inserted ' + ok + '/' + accs.size());
if (ok < accs.size()) {
  for (Database.SaveResult r : sr) {
    if (!r.isSuccess()) System.debug('SCR547-SEED-FAIL ' + r.getErrors()[0].getMessage());
  }
}

// Children for the first 50 fixtures: open work (Opp/Case/Task, D-2) + closed counterparts.
if (@@S@@ <= 1 && @@E@@ >= 50) {
  List<Account> fixtures = [SELECT Id FROM Account WHERE Name LIKE 'TEST-SCRUM547-K00%' ORDER BY Name LIMIT 50];
  List<Opportunity> opps = new List<Opportunity>();
  List<Case> cases = new List<Case>();
  List<Task> tasks = new List<Task>();
  Integer n = 0;
  for (Account a : fixtures) {
    n++;
    Date close = Date.today().addDays(30);
    opps.add(new Opportunity(Name = 'TEST-SCRUM547-OppOpen-' + n, AccountId = a.Id,
      StageName = 'Prospecting', Amount = 1000 + n, CloseDate = close));
    opps.add(new Opportunity(Name = 'TEST-SCRUM547-OppClosed-' + n, AccountId = a.Id,
      StageName = 'Closed Won', Amount = 2000 + n, CloseDate = Date.today().addDays(-10)));
    cases.add(new Case(Origin = 'Web', Subject = 'TEST-SCRUM547 Case open ' + n,
      Status = 'New', AccountId = a.Id));
    cases.add(new Case(Origin = 'Web', Subject = 'TEST-SCRUM547 Case closed ' + n,
      Status = 'Closed', AccountId = a.Id,
      Ursache__c = 'TechnischerFehler', Customer_Satisfaction__c = 'Score_5'));
    tasks.add(new Task(WhatId = a.Id, Subject = 'TEST-SCRUM547 Task open ' + n,
      Status = 'Not Started', ActivityDate = Date.today().addDays(7)));
  }
  Database.insert(opps, false);
  Database.insert(cases, false);
  Database.insert(tasks, false);
  System.debug('SCR547-SEED-CHILDREN opps=' + opps.size() + ' cases=' + cases.size() + ' tasks=' + tasks.size());
}
