// Storage-Probe 3 (Tester): org-weites Limit oder object-spezifisch?
// + AC2-Datenpunkt: CLI-FeedItem-Stand nach dem Migrationslauf.
try {
    insert new Task(Subject = '582 Storage Probe Task',
        OwnerId = UserInfo.getUserId(), ActivityDate = Date.today());
    System.debug('TASK_INSERT_OK');
} catch (Exception e) {
    System.debug('TASK_FAIL|' + e.getTypeName());
}
try {
    Id accId = null;
    for (Account a : [SELECT Id FROM Account LIMIT 1]) { accId = a.Id; }
    insert new Contact(LastName = 'Probe2', AccountId = accId,
        Email = 'probe2_582@example.com');
    System.debug('CONTACT2_OK');
} catch (Exception e) {
    System.debug('CONTACT2_FAIL|' + e.getTypeName());
}
// AC2-Datenpunkt: FeedItems des CLI-Users (Stand nach Migrationlauf,
// 580-Runde war bei 349)
Id mir = UserInfo.getUserId();
Integer feedCli = [SELECT COUNT() FROM FeedItem WHERE ParentId = :mir];
System.debug('582_FEED_CLI|' + feedCli);
// Probe-Records wieder wegraeumen (falls angelegt)
List<Task> pt = [SELECT Id FROM Task WHERE Subject = '582 Storage Probe Task'];
if (!pt.isEmpty()) delete pt;
List<Contact> pc = [SELECT Id FROM Contact WHERE Email = 'probe2_582@example.com'];
if (!pc.isEmpty()) delete pc;
System.debug('DONE582_PROBE3');