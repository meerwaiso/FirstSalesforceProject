// [SCRUM-547] Plan A (Massstab) + Mapping Nord: Praefix 999 -> Meerwais Osmani.
SalesRegionRealignment__c p = new SalesRegionRealignment__c(Effective_Date__c = Date.today());
insert p;
User target = [SELECT Id FROM User WHERE Id = '005WU000017tBhRYAU'];
insert new Realignment_Mapping__c(Realignment__c = p.Id, Region_Name__c = 'TEST-SCRUM547-Nord',
  Postal_Prefixes__c = '999', Target_Owner__c = target.Id);
System.debug('SCR547-PLAN-A ' + p.Id);
