// SCRUM-561 E2E-Cleanup (Tester): sweepet NUR die E2E-Fixtures des Specs
// (Reihenfolge Kinder vor Eltern, Haus 553) plus die vom Reminder-Batch
// erzeugten FeedItems (ParentId = CLI-User, CreatedDate = heute, Marker im Body).
// Readback: SCR561-E2E-CLEANED gesten=... cases=... accounts=... feeds=...
List<FeedItem> feeds = [SELECT Id, Body FROM FeedItem
    WHERE ParentId = '005WU000017tEKLYA2' AND CreatedDate = TODAY];
List<FeedItem> toDelete = new List<FeedItem>();
for (FeedItem f : feeds) {
    if (f.Body != null && f.Body.contains('UEBERFAELLIGE GUTMACHUNGS-GESTE')) {
        toDelete.add(f);
    }
}
if (!toDelete.isEmpty()) { delete toDelete; }

List<Goodwill_Geste__c> gesten = [SELECT Id FROM Goodwill_Geste__c
    WHERE Account__r.Name LIKE 'TEST-561-E2E%'];
Integer nGesten = gesten.size();
if (!gesten.isEmpty()) { delete gesten; }

List<Case> faelle = [SELECT Id FROM Case WHERE Account.Name LIKE 'TEST-561-E2E%'];
Integer nCases = faelle.size();
if (!faelle.isEmpty()) { delete faelle; }

List<Account> konten = [SELECT Id FROM Account WHERE Name LIKE 'TEST-561-E2E%'];
Integer nAccounts = konten.size();
if (!konten.isEmpty()) { delete konten; }

System.debug('SCR561-E2E-CLEANED gesten=' + nGesten + ' cases=' + nCases
    + ' accounts=' + nAccounts + ' feeds=' + toDelete.size());