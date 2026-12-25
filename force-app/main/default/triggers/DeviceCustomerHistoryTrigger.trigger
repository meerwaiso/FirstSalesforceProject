/**
 * SCRUM-564 Product Recall: customer-history rows are written only by
 * DeliveredDeviceHandler and are immutable — every update and every
 * delete is refused, for everyone (design: "Immutabel, kein Update/Delete
 * durch irgendwen"; test map 3 names History explicitly). The design's
 * trigger map omits this trigger; the immutability requirement and the
 * test map need it, so it exists here. Inline check (house shape:
 * CommissionStatementLockTrigger) — there is no logic to delegate.
 */
trigger DeviceCustomerHistoryTrigger on Device_Customer_History__c (
    before update,
    before delete
) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        for (Device_Customer_History__c h : Trigger.new) {
            h.addError('SCRUM-564: customer-history rows are immutable (audit trail, AC2/AC14).');
        }
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        for (Device_Customer_History__c h : Trigger.old) {
            h.addError('SCRUM-564: customer-history rows are never deleted (audit trail).');
        }
    }
}
