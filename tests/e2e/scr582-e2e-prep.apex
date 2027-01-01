// SCRUM-582 PREP (Tester) -- Fixtur-Personen fuer den E-Mail-Match
// (PO-Default: Kopfzeile + E-Mail-Match). Der Batch lost Personen ueber
// Email auf; unbekannt@example.com bleibt absichtlich unloesbar (Skip-Fall).
// Ausserdem: die beiden CSV-Geraetemodelle als Produkte anlegen, sonst
// bleibt Device_Model__c null (Deviation 5) und AC3 waere nicht beweisbar.
// Vorab-Snapshot: FeedItem-Stand des CLI-Users (AC2-Basis).
Account a = [SELECT Id FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
for (String pn : new List<String>{'SCRUM582 Modell X', 'SCRUM582 Modell Y'}) {
    Product2 vorhanden = null;
    for (Product2 cand : [SELECT Id, Name FROM Product2 WHERE Name = :pn LIMIT 1]) {
        vorhanden = cand;
    }
    if (vorhanden == null) {
        insert new Product2(Name = pn, IsActive = true);
        System.debug('582_PREP_PRODUKT|neu|' + pn);
    } else {
        System.debug('582_PREP_PRODUKT|vorhanden|' + pn);
    }
}
for (String em : new List<String>{'scr582.a@example.com', 'scr582.b@example.com', 'scr582.c@example.com'}) {
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, Email FROM Contact WHERE Email = :em LIMIT 1]) {
        vorhanden = cand;
    }
    if (vorhanden == null) {
        insert new Contact(LastName = 'Mig' + em.substring(6, 7), Email = em, AccountId = a.Id);
        System.debug('582_PREP_KONTAKT|' + em);
    } else {
        System.debug('582_PREP_VORHANDEN|' + em + '|' + vorhanden.Id);
    }
}
Integer feedVor = [SELECT COUNT() FROM FeedItem WHERE ParentId = :UserInfo.getUserId()];
System.debug('582_FEED_VOR|' + feedVor);
System.debug('DONE582_PREP');