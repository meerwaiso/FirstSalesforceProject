// SCRUM-555 E2E-Seed (Tester) — idempotente Fixtures fuer
// tests/e2e/SCRUM-555-referenzanfrage.spec.ts
//
// Frische Namen pro Lauf (Prefix TEST-555-E2E-<stamp>); Sweep alter E2E-Fixtures
// (Requests + Cases + Accounts, Kinder zuerst). R2-Fixtures (TEST-555-R2-) werden
// NICHT hier gesweept — sie sind Report-Repro bis Runde-2-Ende (Spec afterAll).
//
// Fixture-Rollen:
//   Echo     unmarkiert            -> AC1 Markierung per UI
//   Delta    gleiches Branche, gueltig  -> AC4 Liste + AC5 Anfrage/Zusage + AC9 Protokoll
//   Beta     andere Branche, gueltig   -> AC4 Reihenfolge + AC5 Ablehnung+Begründung
//   Zeta     abgelaufen (gestern)      -> AC2 Abwesenheit (G2)
//   Eta      Zaehler=2 akt. Quartal     -> AC7 Abwesenheit (G4)
//   Epsilon  offener High-Case         -> AC8 Abwesenheit (G5)
//   Theta    gueltig                   -> AC3 Widerruf per UI
//   Gamma    unmarkiert (Opp-Kunde)    -> Opportunity
//
// Readback: SCR555-E2E-SEEDED pre=... echo=... delta=... beta=... zeta=... eta=...
//           epsilon=... theta=... gamma=... opp=...
List<Account> alt = [SELECT Id FROM Account WHERE Name LIKE 'TEST-555-E2E%'];
if (!alt.isEmpty()) {
    List<Referenzanfrage__c> altReq = [SELECT Id FROM Referenzanfrage__c
        WHERE Account__c IN :alt];
    if (!altReq.isEmpty()) { delete altReq; }
    List<Case> altCase = [SELECT Id FROM Case WHERE AccountId IN :alt];
    if (!altCase.isEmpty()) { delete altCase; }
    delete alt;
}
List<Opportunity> altOpp = [SELECT Id FROM Opportunity
    WHERE Name LIKE 'TEST-555-E2E%'];
if (!altOpp.isEmpty()) { delete altOpp; }

String stamp = DateTime.now().format('yyyy-MM-dd-HHmmss');
String pre = 'TEST-555-E2E-' + stamp;
String curKey = ReferenzanfrageService.quarterKey(Date.today());

Account echo = new Account(Name = pre + '-Echo', Industry = 'Electronics');
insert echo;

Account delta = new Account(Name = pre + '-Delta', Industry = 'Electronics',
    Ist_Referenzkunde__c = true, Referenzart__c = 'Telefon',
    Ansprechpartner_Name__c = 'E2E Delta', Ansprechpartner_Telefon__c = '+49 170 0000',
    Ansprechpartner_Email__c = 'e2e.delta@example.com');
insert delta; // Trigger-Default: Zustimmung_Gueltig_Bis = heute+365

Account beta = new Account(Name = pre + '-Beta', Industry = 'Consulting',
    Ist_Referenzkunde__c = true, Referenzart__c = 'Besuch',
    Zustimmung_Gueltig_Bis__c = Date.today().addDays(30),
    Ansprechpartner_Name__c = 'E2E Beta');
insert beta;

Account zeta = new Account(Name = pre + '-Zeta', Industry = 'Consulting',
    Ist_Referenzkunde__c = true, Referenzart__c = 'Telefon',
    Zustimmung_Gueltig_Bis__c = Date.today().addDays(-1));
insert zeta;

Account eta = new Account(Name = pre + '-Eta', Industry = 'Electronics',
    Ist_Referenzkunde__c = true, Referenzart__c = 'Telefon',
    Zustimmung_Gueltig_Bis__c = Date.today().addDays(60),
    Referenz_Nutzungsschluessel__c = curKey,
    Referenz_Nutzungen_Quartal__c = 2);
insert eta;

Account epsilon = new Account(Name = pre + '-Epsilon', Industry = 'Electronics',
    Ist_Referenzkunde__c = true, Referenzart__c = 'Nur_Nennung',
    Zustimmung_Gueltig_Bis__c = Date.today().addDays(90));
insert epsilon;
insert new Case(AccountId = epsilon.Id, Subject = 'TEST-555-E2E-Beschwerde',
    Status = 'New', Origin = 'Web', Priority = 'High');

Account theta = new Account(Name = pre + '-Theta', Industry = 'Electronics',
    Ist_Referenzkunde__c = true, Referenzart__c = 'Telefon',
    Zustimmung_Gueltig_Bis__c = Date.today().addDays(45));
insert theta;

Account gamma = new Account(Name = pre + '-Gamma', Industry = 'Electronics');
insert gamma;

Opportunity opp = new Opportunity(Name = pre + '-Opp', AccountId = gamma.Id,
    StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
insert opp;

System.debug('SCR555-E2E-SEEDED pre=' + pre + ' echo=' + echo.Id + ' delta=' + delta.Id
    + ' beta=' + beta.Id + ' zeta=' + zeta.Id + ' eta=' + eta.Id
    + ' epsilon=' + epsilon.Id + ' theta=' + theta.Id + ' gamma=' + gamma.Id
    + ' opp=' + opp.Id);