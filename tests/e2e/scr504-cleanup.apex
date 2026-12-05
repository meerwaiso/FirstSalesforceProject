// [SCRUM-504][tester] Cleanup der E2E-Fixtures (afterAll / nach dem Lauf).
// Kinder vor Eltern (Haus-Teardown-Regel). Fremden Account erst dem CLI-User uebertragen
// (OWD Account RW, gemessen 467), dann loeschen — sonst bliebe er im Stock des
// menschlichen Test-Accounts zurueck. Test-Artefakt (nicht deployt).
User me = [SELECT Id FROM User WHERE Username = 'devops-agent@cline.test' LIMIT 1];
List<Account> foreign = [SELECT Id FROM Account WHERE Name = 'TEST-504-E2E-FOREIGN'];
for (Account a : foreign) { a.OwnerId = me.Id; }
if (!foreign.isEmpty()) { update foreign; }

List<Event> evts = [SELECT Id FROM Event WHERE WhatId IN
    (SELECT Id FROM Account WHERE Name LIKE 'TEST-504-E2E%')];
if (!evts.isEmpty()) { delete evts; }

List<Account> accs = [SELECT Id FROM Account WHERE Name LIKE 'TEST-504-E2E%'];
if (!accs.isEmpty()) { delete accs; }

System.debug('CLEANUP events=' + evts.size() + ' accounts=' + accs.size());