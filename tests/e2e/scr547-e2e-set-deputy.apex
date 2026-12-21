// [SCRUM-547] sets the deputy on RepB1's open absence (retry-path fixture step).
Absence__c a = [SELECT Id FROM Absence__c
                WHERE Absent_User__c = '005WU00001BoXQ9YAN' AND End__c >= :Date.today()
                LIMIT 1];
a.Deputy__c = '005WU00001BoXOXYA3'; // RepA1
update a;
System.debug('SCR547-DEPUTY-SET ' + a.Id);
