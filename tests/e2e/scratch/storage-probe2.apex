// Storage-Probe 582 (zweite Route: bleibt der Limit-Fehler aus?)
try {
    Id accId = null;
    for (Account a : [SELECT Id FROM Account LIMIT 1]) { accId = a.Id; }
    insert new Contact(LastName = 'StorageProbe582',
        Email = 'storage.probe582@example.com',
        AccountId = accId);
    System.debug('PROBE_INSERT_OK');
} catch (Exception e) {
    System.debug('PROBE_FAIL|' + e.getTypeName());
}
// Import-Zaehler der Migration (Is_Migrated)
Integer attMig = [SELECT COUNT() FROM Course_Attendance__c WHERE Is_Migrated__c = true];
Integer qualMig = [SELECT COUNT() FROM Qualification__c WHERE Is_Migrated__c = true];
System.debug('582_MIG_STAND|ATT=' + attMig + '|QUAL=' + qualMig);
// Grob-Skala der grossten Objekte (Storage-Ursache)
System.debug('582_COUNTS|ATT_GES=' + [SELECT COUNT() FROM Course_Attendance__c]
    + '|QUAL_GES=' + [SELECT COUNT() FROM Qualification__c]
    + '|BOOKING_GES=' + [SELECT COUNT() FROM Booking__c]
    + '|FEED_GES=' + [SELECT COUNT() FROM FeedItem]);