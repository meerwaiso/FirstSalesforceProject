/**
 * SCRUM-564 Product Recall: contact entries are immutable (AC14); a
 * confirmed entry informs the customer (AC6). Handler: RecallContactHandler.
 */
trigger RecallContactTrigger on Recall_Contact__c (
    before insert,
    before update,
    before delete,
    after insert
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        RecallContactHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        RecallContactHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        RecallContactHandler.handleBeforeDelete(Trigger.old);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        RecallContactHandler.handleAfterInsert(Trigger.new);
    }
}
