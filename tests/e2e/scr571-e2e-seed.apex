// SCRUM-571 E2E-Seed (Test-Org): AC5-Report-Pruefung + UI-Sichtbarkeit.
// A = offener Flag-Kunde OHNE Nummer  -> MUSS im Report stehen
// B = offener Flag-Kunde MIT Nummer   -> darf NICHT im Report stehen
// C = offener Nicht-Flag-Kunde        -> darf NICHT im Report stehen
List<Account> accs = new List<Account>{
    new Account(Name = 'TEST-571-E2E-FLAG', Bestellnummer_Pflicht__c = true),
    new Account(Name = 'TEST-571-E2E-NOFLAG')
};
insert accs;
Id flagId = [SELECT Id FROM Account WHERE Name = 'TEST-571-E2E-FLAG' LIMIT 1].Id;
Id noflagId = [SELECT Id FROM Account WHERE Name = 'TEST-571-E2E-NOFLAG' LIMIT 1].Id;
List<Opportunity> opps = new List<Opportunity>{
    new Opportunity(Name = 'TEST-571-E2E-A ohneNummer', AccountId = flagId,
        StageName = 'Prospecting', CloseDate = Date.today().addDays(30), Amount = 1000),
    new Opportunity(Name = 'TEST-571-E2E-B mitNummer', AccountId = flagId,
        StageName = 'Prospecting', CloseDate = Date.today().addDays(30), Amount = 2000,
        Bestellnummer_Kunde__c = 'BN-571-002'),
    new Opportunity(Name = 'TEST-571-E2E-C keinFlag', AccountId = noflagId,
        StageName = 'Prospecting', CloseDate = Date.today().addDays(30), Amount = 3000)
};
insert opps;
System.debug('seeded opps: ' + opps.size());