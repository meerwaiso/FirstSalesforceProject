/**
 * [SCRUM-507] CommissionStatementLockLineTrigger — the approval lock for the
 * LINES of an approved statement (AC9: "the statement AND ALL ITS LINES are read
 * only for every user, including an administrator").
 *
 * Before update/delete only — the total rollup lives in
 * CommissionStatementLineRollupTrigger and declares the disjoint AFTER events,
 * so the two triggers on this object never collide.
 *
 * A line of an Approved statement can only be reached through its parent, so the
 * parent status is read once for the whole batch (no SOQL in a loop).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
trigger CommissionStatementLockLineTrigger on Commission_Statement_Line__c (before update, before delete) {

    if (CommissionLockGuard.isBypassed()) {
        return;
    }

    // Trigger.new is NULL in a before-delete trigger — iterating it throws a
    // NullPointerException, which took down every line delete including the
    // engine's own stale-line replace. Trigger.old is the delete-side list.
    List<Commission_Statement_Line__c> lines =
        Trigger.isDelete ? Trigger.old : Trigger.new;

    Set<Id> statementIds = new Set<Id>();
    for (Commission_Statement_Line__c l : lines) {
        if (l.Statement__c != null) {
            statementIds.add(l.Statement__c);
        }
    }
    if (statementIds.isEmpty()) {
        return;
    }

    Set<Id> locked = new Set<Id>();
    for (Commission_Statement__c s : [
        SELECT Id
        FROM Commission_Statement__c
        WHERE Id IN :statementIds
          AND Status__c = :CommissionStatementService.STATUS_APPROVED
    ]) {
        locked.add(s.Id);
    }
    if (locked.isEmpty()) {
        return;
    }

    for (Commission_Statement_Line__c l : lines) {
        if (locked.contains(l.Statement__c)) {
            l.addError(CommissionStatementService.MSG_LOCKED);
        }
    }
}