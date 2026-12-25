/**
 * SCRUM-564 Product Recall: affected-customer uniqueness, system-managed
 * lock, never-delete and the account danger-flag recompute (AC5, AC11).
 * Handler: RecallCustomerHandler.
 */
trigger RecallCustomerTrigger on Recall_Customer__c (
    before insert,
    before update,
    before delete,
    after insert,
    after update
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        RecallCustomerHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        RecallCustomerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        RecallCustomerHandler.handleBeforeDelete(Trigger.old);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        RecallCustomerHandler.handleAfterInsert(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        RecallCustomerHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
