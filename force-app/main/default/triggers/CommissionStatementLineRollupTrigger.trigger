/**
 * [SCRUM-507] CommissionStatementLineRollupTrigger — keeps
 * Commission_Statement__c.Total_Commission__c equal to the exact sum of the
 * (rounded) line amounts.
 *
 * Why a trigger and not a formula: the total has to equal the sum of the ROUNDED
 * lines to the cent (T6/AC12), and lines are replaced by delete+insert on every
 * regeneration. A rollup on the AFTER events sees the final state of the whole
 * batch, so "Total == sum(lines)" also holds after a partial recalculation.
 *
 * After insert/update/delete/undelete — disjoint from the lock triggers, which
 * own the BEFORE events on the same two objects.
 *
 * The statement ids come from Trigger.new AND Trigger.oldMap: on a delete
 * Trigger.newMap is empty, and exactly those statements lost lines.
 *
 * @author developer-agent
 * @date 2026-12-5
 */
trigger CommissionStatementLineRollupTrigger on Commission_Statement_Line__c (
    after insert, after update, after delete, after undelete
) {
    Set<Id> statementIds = new Set<Id>();

    // Trigger.new is NULL in an after-delete trigger — iterating it throws a
    // NullPointerException. Only Trigger.old carries the removed rows there.
    if (!Trigger.isDelete) {
        for (Commission_Statement_Line__c l : Trigger.new) {
            if (l.Statement__c != null) {
                statementIds.add(l.Statement__c);
            }
        }
    }
    if (Trigger.isDelete || Trigger.isUndelete) {
        for (Commission_Statement_Line__c l : Trigger.old) {
            if (l.Statement__c != null) {
                statementIds.add(l.Statement__c);
            }
        }
    }

    CommissionStatementLineRollupHandler.rollup(statementIds);
}