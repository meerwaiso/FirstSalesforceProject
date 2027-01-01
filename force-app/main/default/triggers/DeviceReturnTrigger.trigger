/**
 * SCRUM-587 Customer returns of delivered devices: record, track, decide.
 * Entry rules + status machine + system timestamps (before), sales read
 * shares (after). Handler: DeviceReturnHandler.
 */
trigger DeviceReturnTrigger on Device_Return__c (
    before insert,
    before update,
    after insert,
    after update
) {
    if (Trigger.isBefore && Trigger.isInsert) {
        DeviceReturnHandler.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        DeviceReturnHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        DeviceReturnHandler.handleAfterInsert(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        DeviceReturnHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}