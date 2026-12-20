// SCRUM-545 Tester-Seed 2: Limit-Aenderung auf einem FRISCHEN Fixture-Account,
// damit die Field-History-Eintraege (AC6) eindeutig diesem Test gehoeren.
Account c = new Account(Name = 'AAA-SCRUM545-HIST');
insert c;

c.Credit_Limit__c = 50000;
update c;

c.Credit_Limit__c = 75000;
update c;

System.debug('SEEDED-HIST account=' + c.Id);