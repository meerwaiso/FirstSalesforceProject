/**
 * SCRUM-564 Product Recall: affected-device snapshot uniqueness and the
 * system-managed status lock (AC5, AC10). Handler: AffectedDeviceHandler.
 */
trigger AffectedDeviceTrigger on Affected_Device__c (
    before insert,
    before update,
    before delete
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        AffectedDeviceHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        AffectedDeviceHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        AffectedDeviceHandler.handleBeforeDelete(Trigger.old);
    }
}
