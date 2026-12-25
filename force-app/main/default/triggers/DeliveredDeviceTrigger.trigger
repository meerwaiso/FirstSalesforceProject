/**
 * SCRUM-564 Product Recall: delivered-device registry rules (AC1, AC2, AC10).
 * Serial uniqueness guard + product-required guard (before), history rows
 * and the mid-recall move (after update). Handler: DeliveredDeviceHandler.
 */
trigger DeliveredDeviceTrigger on Delivered_Device__c (
    before insert,
    before update,
    after update
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        DeliveredDeviceHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        DeliveredDeviceHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        DeliveredDeviceHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
