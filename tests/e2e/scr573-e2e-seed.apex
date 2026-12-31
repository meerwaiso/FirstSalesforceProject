// SCRUM-573 E2E seed (idempotent: delete-first, Haus-Pattern SCRUM-571/562)
for (Contact c : [SELECT Id FROM Contact WHERE LastName = 'TEST573Pronunciation']) delete c;
for (Account a : [SELECT Id FROM Account WHERE Name = 'TEST-573-E2E']) delete a;
Account acc = new Account(Name = 'TEST-573-E2E');
insert acc;
insert new Contact(LastName = 'TEST573Pronunciation', FirstName = 'Hinweis', AccountId = acc.Id);