/**
 * [SCRUM-507] CommissionStatementLockTrigger — the approval lock (AC9, ADR-5).
 *
 * "After approval the statement and all its lines are read only for every user,
 * including an administrator." FLS cannot express that, so this is a business
 * rule: every update and every delete on an Approved statement or on a line of
 * an Approved statement is rejected with addError.
 *
 * THE CHECK IS ON THE OLD STATUS, not the new one. Checking Trigger.new would
 * only reject writes that KEEP the status Approved, so an editor could flip
 * Approved back to Draft in one move and thereby unlock the record — the lock
 * would be decorative. Trigger.oldMap is what makes "read only from now on"
 * true. (Found while writing the AC9 test.)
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

    // Trigger.new is NULL in a before-delete trigger (see the line trigger).
    List<Commission_Statement__c> rows =
        Trigger.isDelete ? Trigger.old : Trigger.new;

    for (Commission_Statement__c s : rows) {
        Commission_Statement__c old = Trigger.oldMap.get(s.Id);
        // was already approved -> nothing may change it any more, and
        // is being set to approved now -> only the guard's own write may do that
        Boolean wasApproved = old != null && old.Status__c == CommissionStatementService.STATUS_APPROVED;
        Boolean becomingApproved = s.Status__c == CommissionStatementService.STATUS_APPROVED;
        if (wasApproved || becomingApproved) {
            s.addError(CommissionStatementService.MSG_LOCKED);
        }
    }
}