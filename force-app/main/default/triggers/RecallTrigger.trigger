/**
 * SCRUM-564 Product Recall: status machine, approval guards, scope delta
 * and the close rule (AC4, AC8, AC10). Handler: RecallHandler, generation
 * via RecallScopeService.
 */
trigger RecallTrigger on Recall__c (
    before insert,
    before update,
    before delete,
    after update
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        RecallHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        RecallHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        RecallHandler.handleBeforeDelete(Trigger.old);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        RecallHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
