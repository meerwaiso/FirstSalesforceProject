// SCRUM-582 CLEANUP NACH RE-TEST (Lauf 2). LEHRE AUS LAUF 1:
// Kontakte NICHT loeschen - die Attendance-Zeilen bleiben (578-VR
// blockiert Delete) und referenzieren sie; Kontakt-Delete wuerde
// verwaiste Zeilen erzeugen. Geloescht wird nur was frei ist.
List<Qualification__c> q = [SELECT Id FROM Qualification__c WHERE Is_Migrated__c = true AND Contact__c != null];
if (!q.isEmpty()) {
    try { delete q; System.debug('582_CLEAN2|QUALS_WEG|' + q.size()); }
    catch (Exception e) { System.debug('582_CLEAN2|QUALS_BLOCKIERT|' + e.getMessage()); }
}
List<Course__c> k = [SELECT Id FROM Course__c WHERE Title__c LIKE 'SCRUM582 Fixtur Kurs%'];
List<Id> kIds = new List<Id>();
for (Course__c x : k) { kIds.add(x.Id); }
if (!kIds.isEmpty()) {
    List<Course_Device_Model__c> j = [SELECT Id FROM Course_Device_Model__c WHERE Course__c IN :kIds];
    if (!j.isEmpty()) {
        try { delete j; System.debug('582_CLEAN2|JUNCTIONS_WEG|' + j.size()); }
        catch (Exception e) { System.debug('582_CLEAN2|JUNCTIONS_BLOCKIERT|' + e.getMessage()); }
    }
}
List<Product2> p = [SELECT Id FROM Product2 WHERE Name LIKE 'SCRUM582 Modell%'];
if (!p.isEmpty()) {
    try { delete p; System.debug('582_CLEAN2|PRODUKTE_WEG|' + p.size()); }
    catch (Exception e) { System.debug('582_CLEAN2|PRODUKTE_BLOCKIERT|' + e.getMessage()); }
}
System.debug('DONE582_CLEAN2');
