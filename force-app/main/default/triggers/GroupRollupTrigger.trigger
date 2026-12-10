/**
 * [SCRUM-521] Account trigger for the group revenue roll-up (design ADR-3).
 * Second before-update trigger on Account next to AccountLockGuard —
 * deviation from "ein Trigger pro Objekt" is justified in the design
 * (Befund 2): separation of concerns, different fields, no interference
 * (AccountLockGuard only clears Lock_Reason__c on unlock).
 *
 * - before update: cycle prevention (GroupRollupCycleGuard) — an account
 *   can never become its own parent, directly or through several levels;
 *   users get a clear German addError.
 * - after insert/update/delete/undelete: enqueue the async recalc
 *   (GroupRollupEnqueuer). The import transaction stays slim (bulk AC):
 *   it only validates + enqueues; the hierarchy work runs in the
 *   Queueable without an acting user.
 */
trigger GroupRollupTrigger on Account (
    before update, after insert, after update, after delete, after undelete
) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        GroupRollupCycleGuard.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            GroupRollupEnqueuer.afterInsertAccounts(Trigger.new);
        } else if (Trigger.isUpdate) {
            GroupRollupEnqueuer.afterUpdateAccounts(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            GroupRollupEnqueuer.afterDeleteAccounts(Trigger.old);
        } else if (Trigger.isUndelete) {
            GroupRollupEnqueuer.afterUndeleteAccounts(Trigger.new);
        }
    }
}