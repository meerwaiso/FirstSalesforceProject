/**
 * [SCRUM-538] GroupCaseRollupTrigger — feeds the group open-case figures
 * (ADR-6). Second trigger on Case next to the SCRUM-365 contact counter —
 * house pattern (Opportunity carries ~10 triggers, Befund 3 SCRUM-521):
 * separation of concerns, different fields, no interference.
 *
 * Relevance (house pattern CaseOpenCountTrigger, SCRUM-365):
 *  - after insert / delete / undelete: AccountId != null -> enqueue
 *  - after update: AccountId (re-hanging) OR Status (open/close) changed
 *    -> enqueue OLD and NEW AccountId, so both groups recompute
 *  - Case.AccountId == null is SKIPPED on every path: no account, no
 *    group (documented in GroupRollupEnqueuer so it is no silent hole).
 *
 * The trigger only ENQUEUES (GroupRollupEnqueuer -> GroupRollupJob ->
 * GroupRollupService.recalc) — no aggregation in the synchronous path
 * (ADR-7: a single case event must not slow down normal work).
 */
trigger GroupCaseRollupTrigger on Case (
    after insert, after update, after delete, after undelete
) {
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            GroupRollupEnqueuer.afterInsertCases(Trigger.new);
        } else if (Trigger.isUpdate) {
            GroupRollupEnqueuer.afterUpdateCases(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            GroupRollupEnqueuer.afterDeleteCases(Trigger.old);
        } else if (Trigger.isUndelete) {
            GroupRollupEnqueuer.afterUndeleteCases(Trigger.new);
        }
    }
}