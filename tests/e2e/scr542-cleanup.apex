// SCRUM-542 E2E cleanup — delete AAA-SCRUM-542-* fixtures (tasks first, then contacts).
// Run: sf apex run -f tests/e2e/scr542-cleanup.apex --target-org Test-Org
List<Task> t = [SELECT Id FROM Task WHERE WhoId IN (SELECT Id FROM Contact WHERE LastName LIKE 'AAA-SCRUM-542-%')];
if (!t.isEmpty()) { delete t; }
List<Contact> c = [SELECT Id FROM Contact WHERE LastName LIKE 'AAA-SCRUM-542-%'];
if (!c.isEmpty()) { delete c; }
System.debug('CLEANUP542 deleted tasks=' + t.size() + ' contacts=' + c.size());