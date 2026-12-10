/**
 * [SCRUM-521] Opportunity trigger for the group revenue roll-up (design
 * ADR-3). Opportunity already carries ~10 triggers — multiple triggers per
 * object is the de-facto house pattern there (design Befund 3).
 *
 * after insert/update/delete/undelete: dedupe the relevant AccountIds and
 * enqueue ONE GroupRollupJob per trigger invocation (GroupRollupEnqueuer).
 * Relevant change fields: AccountId, Amount, CloseDate, StageName (StageName
 * drives the IsWon/IsClosed aggregates). The import transaction stays slim
 * (bulk AC: thousands of deals) — only validation-free enqueue happens here.
 */
trigger OpportunityGroupRollupTrigger on Opportunity (
    after insert, after update, after delete, after undelete
) {
    if (Trigger.isInsert) {
        GroupRollupEnqueuer.afterInsertOpps(Trigger.new);
    } else if (Trigger.isUpdate) {
        GroupRollupEnqueuer.afterUpdateOpps(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isDelete) {
        GroupRollupEnqueuer.afterDeleteOpps(Trigger.old);
    } else if (Trigger.isUndelete) {
        GroupRollupEnqueuer.afterUndeleteOpps(Trigger.new);
    }
}