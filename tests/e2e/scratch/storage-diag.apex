// Storage-Diagnose 582: was frisst den Daten-Speicher?
// (Sichtbare Bestaende zaehlen; der Papierkorb ist per SOQL unsichtbar.)
System.debug('582_STD|ATTACH=' + [SELECT COUNT() FROM Attachment]
    + '|DOC=' + [SELECT COUNT() FROM Document]
    + '|NOTE=' + [SELECT COUNT() FROM Note]
    + '|EMAILMSG=' + [SELECT COUNT() FROM EmailMessage]
    + '|TASK=' + [SELECT COUNT() FROM Task]
    + '|EVENT=' + [SELECT COUNT() FROM Event]
    + '|CONTENTVERSION=' + [SELECT COUNT() FROM ContentVersion]
    + '|FEEDCOMMENT=' + [SELECT COUNT() FROM FeedComment]);
System.debug('582_BIZ|CONTACT=' + [SELECT COUNT() FROM Contact]
    + '|ACCOUNT=' + [SELECT COUNT() FROM Account]
    + '|USER=' + [SELECT COUNT() FROM User]
    + '|CASE=' + [SELECT COUNT() FROM Case]
    + '|OPP=' + [SELECT COUNT() FROM Opportunity]
    + '|LEAD=' + [SELECT COUNT() FROM Lead]
    + '|COURSE=' + [SELECT COUNT() FROM Course__c]
    + '|PRODUCT=' + [SELECT COUNT() FROM Product2]
    + '|CDATE=' + [SELECT COUNT() FROM Course_Date__c]
    + '|FEES=' + [SELECT COUNT() FROM Cancellation_Fee__c]);
// Groesste Attachments (Date groesse in MB)
List<Attachment> big = [SELECT Id, Name, BodyLength, ContentType FROM Attachment
                        ORDER BY BodyLength DESC LIMIT 5];
for (Attachment a : big) {
    System.debug('582_BIGATT|' + a.Name + '|' + (a.BodyLength / 1048576) + 'MB|' + a.ContentType);
}
System.debug('DONE582_DIAG');