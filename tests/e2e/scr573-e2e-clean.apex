// SCRUM-573 E2E cleanup (children before parents)
for (Contact c : [SELECT Id FROM Contact WHERE LastName = 'TEST573Pronunciation']) delete c;
for (Account a : [SELECT Id FROM Account WHERE Name = 'TEST-573-E2E']) delete a;