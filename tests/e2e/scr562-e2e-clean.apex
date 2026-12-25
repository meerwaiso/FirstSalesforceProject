// [SCRUM-562] Cleanup v2 nach Tester-Evidenz.
// v1-Fehler: FeedItem.Body ist in SOQL-WHERE nicht filterbar ('can not be
// filtered in a query call') — Body-Filter jetzt in Apex nach dem Abruf.
// ADR-9-Audit-Lock: ABGELAUFENE Vertraege sind nicht loeschbar (Guard
// addError) — V3 bleibt als dokumentierter Rest in der Org (Ende < TODAY).
// Nur der Oesterliche Teil + Kinder + Deals + Accounts (ausser dem von V3)
// wird geloescht. Rest-Verifikation am Ende.

// ---------- FeedItems (Notifier lag auf User-Feed, Body nicht SOQL-filterbar) ----------
List<FeedItem> candFeeds = [SELECT Id, Body FROM FeedItem
    WHERE ParentId = '005WU000017tEKLYA2' AND CreatedDate = TODAY];
List<FeedItem> feeds = new List<FeedItem>();
for (FeedItem f : candFeeds) {
    if (f.Body != null && f.Body.contains('Rahmenvertrag "RV-')) { feeds.add(f); }
}
if (!feeds.isEmpty()) { delete feeds; }

// ---------- Accounts + Vertraege ----------
List<Account> accounts = [SELECT Id FROM Account WHERE Name LIKE 'TEST-562-E2E-%'];
List<Id> accIds = new List<Id>();
for (Account a : accounts) { accIds.add(a.Id); }

List<Rahmenvertrag__c> vertraege = accIds.isEmpty()
    ? new List<Rahmenvertrag__c>()
    : [SELECT Id, Kunde__c, Ende_Datum__c FROM Rahmenvertrag__c WHERE Kunde__c IN :accIds];
List<Rahmenvertrag__c> toDelete = new List<Rahmenvertrag__c>();
Set<Id> accOfExpired = new Set<Id>();
List<Rahmenvertrag__c> expired = new List<Rahmenvertrag__c>();
for (Rahmenvertrag__c v : vertraege) {
    if (v.Ende_Datum__c >= Date.today()) {
        toDelete.add(v);
    } else {
        expired.add(v);
        if (v.Kunde__c != null) { accOfExpired.add(v.Kunde__c); }
    }
}
// ADR-9-Lock LIVE-Probe (Architect-Punkt 8): Loeschen eines abgelaufenen
// Vertrags muss mit addError abgewiesen werden. Harmlos: addError aendert
// nichts; der SaveResult wird als Guard-Nachweis gdebuggt.
if (!expired.isEmpty()) {
    Database.DeleteResult[] lockResults = Database.delete(expired, false);
    for (Database.DeleteResult sr : lockResults) {
        if (!sr.isSuccess()) {
            for (Database.Error e : sr.getErrors()) {
                System.debug('SCR562-GUARD-PROBE delete-expired ABGEWIESEN: ' + e.getMessage());
            }
        } else {
            System.debug('SCR562-GUARD-PROBE FEHLGESCHLAGEN: abgelaufener Vertrag wurde geloescht!');
        }
    }
}

// Kinder aller Fixtures (auch der abgelaufene Vertrag hat Kinder-Hygiene).
List<Id> allVIds = new List<Id>();
for (Rahmenvertrag__c v : vertraege) { allVIds.add(v.Id); }
if (!allVIds.isEmpty()) {
    List<Rahmenvertrag_Stufe__c> stufen = [SELECT Id FROM Rahmenvertrag_Stufe__c WHERE Vertrag__c IN :allVIds];
    if (!stufen.isEmpty()) { Database.delete(stufen, false); }
    List<Rahmenvertrag_Ausnahme__c> ausnahmen = [SELECT Id FROM Rahmenvertrag_Ausnahme__c WHERE Vertrag__c IN :allVIds];
    if (!ausnahmen.isEmpty()) { Database.delete(ausnahmen, false); }
    List<Rahmenvertrag_Historie__c> historie = [SELECT Id FROM Rahmenvertrag_Historie__c WHERE Vertrag__c IN :allVIds];
    if (!historie.isEmpty()) { Database.delete(historie, false); }
    if (!toDelete.isEmpty()) { Database.delete(toDelete, false); }
}

// ---------- Deals ----------
List<Opportunity> opps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-562-E2E-%'];
if (!opps.isEmpty()) { delete opps; }

// ---------- Accounts (nur die ohne abgelaufenen Vertrag) ----------
List<Account> toDeleteAcc = new List<Account>();
for (Account a : accounts) {
    if (!accOfExpired.contains(a.Id)) { toDeleteAcc.add(a); }
}
if (!toDeleteAcc.isEmpty()) { Database.delete(toDeleteAcc, false); }

// ---------- Rest-Verifikation ----------
Integer restV = [SELECT COUNT() FROM Rahmenvertrag__c WHERE Kunde__c IN :accIds];
Integer restA = [SELECT COUNT() FROM Account WHERE Name LIKE 'TEST-562-E2E-%'];
Integer restO = [SELECT COUNT() FROM Opportunity WHERE Name LIKE 'TEST-562-E2E-%'];
Integer restF = [SELECT COUNT() FROM FeedItem WHERE ParentId = '005WU000017tEKLYA2' AND CreatedDate = TODAY];
System.debug('SCR562-CLEANED v2: geloescht vertraege=' + toDelete.size() + ' opps=' + opps.size()
    + ' accounts=' + toDeleteAcc.size() + ' feeds=' + feeds.size()
    + ' | REST (erwartet: vertraege=1 [V3 Audit-Lock], accounts=1 [acc3], opps=0, feeds=0): '
    + 'vertraege=' + restV + ' accounts=' + restA + ' opps=' + restO + ' feeds=' + restF);