/**
 * [SCRUM-497] Thin dispatcher (house: SCRUM-384 AccountLockGuard).
 * before-phase computes the pairs, so the check really runs before the save (ADR-2);
 * after-phase only enqueues the notification (record Ids exist there, AC1 links).
 * Nothing here may throw: a throw would block a save or abort an import (ADR-4, ADR-8).
 */
trigger CustomerDuplicateGuardTrigger on Account (before insert, after insert, before update, after update) {
    try {
        if (Trigger.isInsert && Trigger.isBefore) {
            CustomerDuplicateService.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isInsert && Trigger.isAfter) {
            CustomerDuplicateService.handleAfterInsert(Trigger.new);
        } else if (Trigger.isUpdate && Trigger.isBefore) {
            CustomerDuplicateService.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isUpdate && Trigger.isAfter) {
            CustomerDuplicateService.handleAfterUpdate(Trigger.new, Trigger.oldMap);
        }
    } catch (Exception guardFailure) {
        System.debug('SCRUM-497 guard degraded without blocking the save: ' + guardFailure.getMessage());
    }
}
