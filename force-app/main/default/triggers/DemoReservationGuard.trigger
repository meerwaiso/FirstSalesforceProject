/**
 * SCRUM-553 Demo Reservation: conflict engine (AC1-3, AC6), AC4 permission
 * gate, AC5 pickup flow.
 * The phase test matters: Trigger.isInsert/isUpdate are true in BOTH the
 * before and the after event, so every handler call is pinned to its phase.
 * Handler: DemoReservationGuard.
 */
trigger DemoReservationGuard on Demo_Reservation__c (before insert, before update, after update) {
    if (Trigger.isBefore && Trigger.isInsert) {
        DemoReservationGuard.handleBeforeInsert(Trigger.new);
    }
    if (Trigger.isBefore && Trigger.isUpdate) {
        DemoReservationGuard.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        DemoReservationGuard.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}
