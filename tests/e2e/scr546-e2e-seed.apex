List<Account> sweep = [SELECT Id FROM Account WHERE Name LIKE 'AAA-SCRUM546%'];
if (!sweep.isEmpty()) delete sweep;
Account a = new Account(Name = 'AAA-SCRUM546-E2E-HIST');
insert a;
a.Credit_Limit__c = 50000;
update a;
a.Credit_Limit__c = 75000;
update a;
System.debug('SCR546-E2E-SEEDED ' + a.Id + ' limit=' + a.Credit_Limit__c);