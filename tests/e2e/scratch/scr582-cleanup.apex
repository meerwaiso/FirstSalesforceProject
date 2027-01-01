// SCRUM-582 CLEANUP (Tester) -- User-Anweisung: eigene Testsaetze nach
// dem Urteil loeschen. Kinder vor Eltern (Haus-Teardown). Wenn Guards
// (DateCloseGuard / Restrict-Lookup) loeschen blocken, wird das hier
// sichtbar und im Urteil ehrlich vermerkt.
// 1) Qualifikationen (Shares kaskadieren mit)
List<Qualification__c> q = [SELECT Id FROM Qualification__c WHERE Is_Migrated__c = true];
if (!q.isEmpty()) {
    try { delete q; System.debug('582_CLEAN|QUALS_WEG|' + q.size()); }
    catch (Exception e) { System.debug('582_CLEAN|QUALS_BLOCKIERT|' + e.getMessage()); }
}
// 2) Attendance
List<Course_Attendance__c> a = [SELECT Id FROM Course_Attendance__c WHERE Is_Migrated__c = true];
if (!a.isEmpty()) {
    try { delete a; System.debug('582_CLEAN|ATT_WEG|' + a.size()); }
    catch (Exception e) { System.debug('582_CLEAN|ATT_BLOCKIERT|' + e.getMessage()); }
}
// 3) Termine der Fixtur-Kurse
List<Id> kIds = new List<Id>();
List<Course__c> k = [SELECT Id FROM Course__c WHERE Title__c LIKE 'SCRUM582 Fixtur Kurs%'];
if (!k.isEmpty()) {
    for (Course__c x : k) { kIds.add(x.Id); }
    List<Course_Date__c> t = [SELECT Id FROM Course_Date__c WHERE Course__c IN :kIds];
    if (!t.isEmpty()) {
        try { delete t; System.debug('582_CLEAN|TERMINE_WEG|' + t.size()); }
        catch (Exception e) { System.debug('582_CLEAN|TERMINE_BLOCKIERT|' + e.getMessage()); }
    }
}
// 4) Junctions der Fixtur-Kurse (VOR den Kursen -- Restrict-Lookup-Fall)
if (!kIds.isEmpty()) {
    List<Course_Device_Model__c> j = [SELECT Id FROM Course_Device_Model__c WHERE Course__c IN :kIds];
    if (!j.isEmpty()) {
        try { delete j; System.debug('582_CLEAN|JUNCTIONS_WEG|' + j.size()); }
        catch (Exception e) { System.debug('582_CLEAN|JUNCTIONS_BLOCKIERT|' + e.getMessage()); }
    }
}
// 5) Kurse
if (!k.isEmpty()) {
    try { delete k; System.debug('582_CLEAN|KURSE_WEG|' + k.size()); }
    catch (Exception e) { System.debug('582_CLEAN|KURSE_BLOCKIERT|' + e.getMessage()); }
}
// 6) Produkte + Kontakte
List<Product2> p = [SELECT Id FROM Product2 WHERE Name LIKE 'SCRUM582 Modell%'];
if (!p.isEmpty()) {
    try { delete p; System.debug('582_CLEAN|PRODUKTE_WEG|' + p.size()); }
    catch (Exception e) { System.debug('582_CLEAN|PRODUKTE_BLOCKIERT|' + e.getMessage()); }
}
List<Contact> c = [SELECT Id FROM Contact WHERE Email IN ('scr582.a@example.com', 'scr582.b@example.com', 'scr582.c@example.com')];
if (!c.isEmpty()) {
    try { delete c; System.debug('582_CLEAN|KONTAKTE_WEG|' + c.size()); }
    catch (Exception e) { System.debug('582_CLEAN|KONTAKTE_BLOCKIERT|' + e.getMessage()); }
}
System.debug('DONE582_CLEANUP');