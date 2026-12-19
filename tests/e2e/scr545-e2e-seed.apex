// SCRUM-545 E2E-Seed: sweeppt ALLE AAA-SCRUM545%-Fixtures (Alt-Bestand + HIST, Haus 497:
// Spec darf keine Org-Datensätze hinterlassen und ist damit re-run-fähig) und legt die
// E2E-Fixtures neu an. Kinder vor Eltern löschen (Haus-Teardown).
List<Opportunity> oldOpps = [SELECT Id FROM Opportunity WHERE Name LIKE 'AAA-SCRUM545%'];
if (!oldOpps.isEmpty()) delete oldOpps;
List<Account> oldAccs = [SELECT Id FROM Account WHERE Name LIKE 'AAA-SCRUM545%'];
if (!oldAccs.isEmpty()) delete oldAccs;

Account kunde = new Account(
    Name = 'AAA-SCRUM545-E2E-KUNDE',
    Credit_Limit__c = 100000,
    Outstanding_Balance__c = 60000
);
insert kunde;
Account unlimited = new Account(Name = 'AAA-SCRUM545-E2E-UNLIMITED');
insert unlimited;

Date cd = Date.today().addDays(30);

insert new Opportunity(
    Name = 'AAA-SCRUM545-E2E-BLOCK',
    AccountId = kunde.Id, StageName = 'Proposal/Price Quote',
    Amount = 50000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-E2E-FREIGABE',
    AccountId = kunde.Id, StageName = 'Negotiation/Review',
    Amount = 50000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-E2E-UNTERLIMIT',
    AccountId = kunde.Id, StageName = 'Proposal/Price Quote',
    Amount = 30000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-E2E-FRUHPHASE',
    AccountId = kunde.Id, StageName = 'Qualification',
    Amount = 50000, CloseDate = cd
);
insert new Opportunity(
    Name = 'AAA-SCRUM545-E2E-UNBESCHRAENKT',
    AccountId = unlimited.Id, StageName = 'Proposal/Price Quote',
    Amount = 1000000, CloseDate = cd
);

System.debug('SCR545-E2E-SEEDED kunde=' + kunde.Id + ' unlimited=' + unlimited.Id);