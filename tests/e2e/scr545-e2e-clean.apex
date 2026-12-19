// SCRUM-545 E2E-Cleanup: entfernt ALLE AAA-SCRUM545%-Fixtures (Kinder vor Eltern).
List<Opportunity> opps = [SELECT Id FROM Opportunity WHERE Name LIKE 'AAA-SCRUM545%'];
if (!opps.isEmpty()) delete opps;
List<Account> accs = [SELECT Id FROM Account WHERE Name LIKE 'AAA-SCRUM545%'];
if (!accs.isEmpty()) delete accs;
System.debug('SCR545-E2E-CLEANED opps=' + opps.size() + ' accounts=' + accs.size());