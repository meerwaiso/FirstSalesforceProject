List<Account> sweep = [SELECT Id FROM Account WHERE Name LIKE 'AAA-SCRUM546%'];
if (!sweep.isEmpty()) delete sweep;
System.debug('SCR546-E2E-CLEANED ' + sweep.size());