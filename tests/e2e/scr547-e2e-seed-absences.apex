// [SCRUM-547] Absence-Fixtures (eigene Tx: AbsenceSyncTrigger moegliche User-DML -> Mixed-DML-Schutz).
// Abs1: Meerwais abwesend, Deputy = devops-agent (CLI). Abs2: RepB1 abwesend, OHNE Deputy.
insert new Absence__c(Absent_User__c = '005WU000017tBhRYAU', Deputy__c = '005WU000017tEKLYA2',
  Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(30));
insert new Absence__c(Absent_User__c = '005WU00001BoXQ9YAN',
  Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(30));
System.debug('SCR547-ABSENCES done');
