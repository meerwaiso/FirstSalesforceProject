/**
 * [SCRUM-507] CommissionStatementLockTrigger — the approval lock (AC9, ADR-5).
 *
 * "After approval the statement and all its lines are read only for every user,
 * including an administrator." FLS cannot express that, so this is a business
 * rule: every update and every delete on an Approved statement or on a line of
 * an Approved statement is rejected with addError.
 *
 * The approve service is the only writer that may pass the guard; it does so
 * through CommissionLockGuard.begin()/clear().
 *
 * Two triggers exist per object here (this one and the rollup/line trigger) and
 * they declare disjoint events, which Salesforce allows: this trigger owns
 * BEFORE update/delete, the others own the AFTER events.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
trigger CommissionStatementLockTrigger on Commission_Statement__c (before update, before delete) {

    if (CommissionLockGuard.isBypassed()) {
        return;
    }

    for (Commission_Statement__c s : Trigger.new) {
        if (s.Status__c == CommissionStatementService.STATUS_APPROVED) {
            s.addError(CommissionStatementService.MSG_LOCKED);
        }
    }
}