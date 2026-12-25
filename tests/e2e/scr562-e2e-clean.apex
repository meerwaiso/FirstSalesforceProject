// [SCRUM-562] Cleanup nach Tester-Evidenz (Haus-Form 561: Kinder vor Eltern,
// Rest-Verifikation am Ende). Laeuft NACH dem E2E-Report-Lauf.
// Loescht: Notifier-FeedItems (User-Feed, Body mit 'Rahmenvertrag "RV-'),
// Stufen/Ausnahmen/Historie, Vertraege, Won-Deals, Accounts — alles was der
// Seed (TEST-562-E2E-*) angelegt hat. Danach COUNT()-Readback = 0.

List<Account> accounts = [SELECT Id FROM Account WHERE Name LIKE 'TEST-562-E2E-%'];
List<Id> accIds = new List<Id>();
for (Account a : accounts) { accIds.add(a.Id); }

List<Rahmenvertrag__c> vertraege = accIds.isEmpty()
    ? new List<Rahmenvertrag__c>()
    : [SELECT Id FROM Rahmenvertrag__c WHERE Kunde__c IN :accIds];
List<Id> vIds = new List<Id>();
for (Rahmenvertrag__c v : vertraege) { vIds.add(v.Id); }

// Notifier-FeedItems liegen auf USER-Feeds (ParentId=User), Body nennt RV-Nummern.
List<FeedItem> feeds = [SELECT Id FROM FeedItem WHERE Body LIKE '%Rahmenvertrag "RV-%'];
if (!feeds.isEmpty()) { delete feeds; }

if (!vIds.isEmpty()) {
    List<Rahmenvertrag_Stufe__c> stufen = [SELECT Id FROM Rahmenvertrag_Stufe__c WHERE Vertrag__c IN :vIds];
    if (!stufen.isEmpty()) { delete stufen; }
    List<Rahmenvertrag_Ausnahme__c> ausnahmen = [SELECT Id FROM Rahmenvertrag_Ausnahme__c WHERE Vertrag__c IN :vIds];
    if (!ausnahmen.isEmpty()) { delete ausnahmen; }
    List<Rahmenvertrag_Historie__c> historie = [SELECT Id FROM Rahmenvertrag_Historie__c WHERE Vertrag__c IN :vIds];
    if (!historie.isEmpty()) { delete historie; }
    delete vertraege;
}
List<Opportunity> opps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-562-E2E-%'];
if (!opps.isEmpty()) { delete opps; }
if (!accounts.isEmpty()) { delete accounts; }

// Rest-Verifikation (Haus: nach Sweep nachmessen).
Integer restV = [SELECT COUNT() FROM Rahmenvertrag__c WHERE Kunde__c IN :accIds];
Integer restA = [SELECT COUNT() FROM Account WHERE Name LIKE 'TEST-562-E2E-%'];
Integer restO = [SELECT COUNT() FROM Opportunity WHERE Name LIKE 'TEST-562-E2E-%'];
Integer restF = [SELECT COUNT() FROM FeedItem WHERE Body LIKE '%Rahmenvertrag "RV-%'];
System.debug('SCR562-CLEANED vertraege=' + vertraege.size() + ' stufen/ausnahmen/historie + feeds=' + feeds.size()
    + ' opps=' + opps.size() + ' accounts=' + accounts.size()
    + ' | REST: vertraege=' + restV + ' accounts=' + restA + ' opps=' + restO + ' feeds=' + restF);