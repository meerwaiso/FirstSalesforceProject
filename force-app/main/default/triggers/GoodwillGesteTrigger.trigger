/**
 * [SCRUM-561] Dünne Trigger-Delegation fuer Goodwill_Geste__c — alle Logik
 * liegt in GoodwillGesteHandler (House-Shape FollowupObligationTrigger).
 *
 * after insert: keine Rollups (ADR-6).
 */
trigger GoodwillGesteTrigger on Goodwill_Geste__c (before insert, before update) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            GoodwillGesteHandler.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            GoodwillGesteHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
        }
    }
}