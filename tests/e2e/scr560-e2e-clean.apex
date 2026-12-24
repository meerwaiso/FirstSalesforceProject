// SCRUM-560 E2E-Cleanup (Developer): sweepet NUR die E2E-Fixtures des Specs.
// Readback: SCR560-E2E-CLEANED rest=0
List<Account> acc = [SELECT Id FROM Account WHERE Name LIKE 'TEST-560-E2E%'];
if (!acc.isEmpty()) { delete acc; }
List<Account> rest = [SELECT Id FROM Account WHERE Name LIKE 'TEST-560-E2E%'];
System.debug('SCR560-E2E-CLEANED rest=' + rest.size());