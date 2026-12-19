// SCRUM-545 Tester-Seed: Fixtures fuer E2E (ListView AC7, Field-History AC6, Gate-Toast AC2)
// Namenskonvention AAA-... sortiert vor Bestand (List View page 1, Haus 541).
Account a = new Account(
    Name = 'AAA-SCRUM545-KUNDE',
    Credit_Limit__c = 100000,
    Outstanding_Balance__c = 60000
);
insert a;

Account b = new Account(Name = 'AAA-SCRUM545-UNLIMITED');
insert b;

Date cd = Date.today().addDays(30);

insert new Opportunity(
    Name = 'AAA-SCRUM545-UEBERSCHREITEND',
    AccountId = a.Id, StageName = 'Proposal/Price Quote',
    Amount = 50000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-UNTERLIMIT',
    AccountId = a.Id, StageName = 'Proposal/Price Quote',
    Amount = 30000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-FRUHPHASE',
    AccountId = a.Id, StageName = 'Qualification',
    Amount = 50000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-UNBESCHRAENKT',
    AccountId = b.Id, StageName = 'Proposal/Price Quote',
    Amount = 1000000, CloseDate = cd
);

System.debug('SEEDED accounts=' + a.Id + '/' + b.Id);