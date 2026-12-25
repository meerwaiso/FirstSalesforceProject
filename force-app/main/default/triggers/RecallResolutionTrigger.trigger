/**
 * SCRUM-564 Product Recall: resolution entries are immutable (AC14); an
 * entry resolves its device and drives the customer to Finished (AC8).
 * Handler: RecallResolutionHandler.
 */
trigger RecallResolutionTrigger on Recall_Resolution__c (
    before insert,
    before update,
    before delete,
    after insert
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        RecallResolutionHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        RecallResolutionHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        RecallResolutionHandler.handleBeforeDelete(Trigger.old);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        RecallResolutionHandler.handleAfterInsert(Trigger.new);
    }
}
