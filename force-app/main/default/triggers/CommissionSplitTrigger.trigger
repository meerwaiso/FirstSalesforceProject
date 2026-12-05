/**
 * [SCRUM-507] CommissionSplitTrigger — thin dispatcher for the deal splits.
 * Before events validate (AC6), after events flag the deal (AC6 "not silently
 * dropped"). All logic lives in CommissionSplitHandler; one call per run.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
trigger CommissionSplitTrigger on Deal_Commission_Split__c (
    before insert, before update, after insert, after update, after delete, after undelete
) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            CommissionSplitHandler.validateSplits(Trigger.new, null);
        } else if (Trigger.isUpdate) {
            CommissionSplitHandler.validateSplits(Trigger.new, Trigger.oldMap);
        }
    } else {
        Set<Id> dealIds = new Set<Id>();
        if (Trigger.isDelete) {
            for (Deal_Commission_Split__c s : Trigger.old) {
                if (s.Opportunity__c != null) {
                    dealIds.add(s.Opportunity__c);
                }
            }
        } else {
            for (Deal_Commission_Split__c s : Trigger.new) {
                if (s.Opportunity__c != null) {
                    dealIds.add(s.Opportunity__c);
                }
            }
        }
        if (!dealIds.isEmpty()) {
            CommissionSplitHandler.refreshDealFlags(dealIds);
        }
    }
}