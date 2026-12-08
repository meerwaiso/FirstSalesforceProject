// [SCRUM-516][tester] E2E-Cleanup: Fixture-Leads löschen (Leak pro Run vermeiden).
List<Lead> fixtures = [SELECT Id FROM Lead WHERE Company LIKE 'TEST-SCRUM-516-%'];
if (fixtures.isEmpty()) {
    System.debug('CLEANUP_SKIP nichts vorhanden');
    return;
}
// Kinder (Tasks) zuerst, dann Leads (Haus-Teardown-Regel).
List<Task> tasks = [SELECT Id FROM Task WHERE WhoId IN :fixtures];
if (!tasks.isEmpty()) { delete tasks; }
delete fixtures;
System.debug('CLEANUP_DONE ' + fixtures.size() + ' Leads, ' + tasks.size() + ' Tasks');