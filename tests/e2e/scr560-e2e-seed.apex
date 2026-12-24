// SCRUM-560 E2E-Seed (Developer) — idempotente Fixtures fuer
// tests/e2e/SCRUM-560-besuchsinformation.spec.ts
//
// Frische Namen pro Lauf (Prefix TEST-560-E2E-<stamp>); Sweep alter E2E-Fixtures
// zuerst (Haus 555). Laeuft als CLI-User (Agent_Field_Access grantet die Felder).
//
// Fixture-Rollen:
//   Alpha  Anmeldung=true + Ansprechpartner + Schutzausruestung + Hinweis
//          -> muss im Report stehen (AC5) + Record-Page-Sektion (AC1)
//   Beta   Anmeldung=false, keine Besuchsinformation
//          -> darf NICHT im Report stehen (Filter-Gegenprobe, AC5)
// Readback: SCR560-E2E-SEEDED pre=... alpha=... beta=...
List<Account> alt = [SELECT Id FROM Account WHERE Name LIKE 'TEST-560-E2E%'];
if (!alt.isEmpty()) { delete alt; }

String stamp = DateTime.now().format('yyyy-MM-dd-HHmmss');
String pre = 'TEST-560-E2E-' + stamp;

Account alpha = new Account(
    Name = pre + '-Alpha',
    BillingCity = 'Berlin',
    Besuch_Anmeldung_Erforderlich__c = true,
    Besuch_Anmeldung_Ansprechpartner__c = 'Empfang +49 30 1111',
    Besuch_Schutzausruestung_Erforderlich__c = true,
    Besuch_Ankunftshinweis__c = 'Parkplatz P2, Meldung in der Reception');
Account beta = new Account(
    Name = pre + '-Beta',
    BillingCity = 'Hamburg');
insert new List<Account>{ alpha, beta }; // EIN Bulk-Insert (Haus-Lehre Bulk)

System.debug('SCR560-E2E-SEEDED pre=' + pre
    + ' alpha=' + alpha.Id + ' beta=' + beta.Id);