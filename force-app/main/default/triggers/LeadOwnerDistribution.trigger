/**
 * [SCRUM-487] The single entry point for automatic Lead-owner distribution
 * (ADR-1). House shape: LeadCompanySizeCarry (SCRUM-476), LeadDuplicateGuard.
 *
 * WHY ONE TRIGGER FOR BOTH HALVES: the before-insert half assigns the owner
 * (AC1-AC10), the before-update half marks a hand move (AC13). SCRUM-459
 * measured that a second beforeUpdate would have to re-fire the assignment
 * for its writes to carry, and a half that fires late cannot see the owner
 * change any more — so ONE trigger owns both and fires in one place.
 *
 * ORDERING MEASURED IN THIS ORG: a beforeUpdate that fires BEFORE the
 * assignment writes its values is useless (SCRUM-459: the follow-up half
 * needed a second beforeUpdate to re-fire). This class therefore owns AC13
 * itself instead of delegating it to a generic handover trigger.
 *
 * AC3 HARD RULE (an import must never fail because of the distribution, and
 * SCRUM-449 showed what happens when it does not hold): every exception is
 * caught at the LOWEST level inside the handler. A trigger that rethrows
 * fails the imported records themselves — "17/17 components green and 0 of
 * 13 records flagged" was the old failure mode.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
trigger LeadOwnerDistribution on Lead (before insert, before update) {
    // DIAGNOSTIC (probe): Trigger.old and Trigger.oldMap are NULL — not empty
    // lists — on an insert (measured: NullPointerException at this line raised
    // as CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY), so never dereference them
    // without a null check.
    System.debug('SCRUM-487 TRIGGER fired: insert=' + Trigger.isInsert
        + ' update=' + Trigger.isUpdate
        + ' new=' + (Trigger.new == null ? 0 : Trigger.new.size()));
    if (Trigger.isInsert) {
        // AC1-AC10: a lead that comes in gets its region colleague.
        LeadOwnerDistributionHandler.assignOnInsert(Trigger.new);
    } else if (Trigger.isUpdate) {
        // AC13: a colleague moved a lead by hand — record it, never decide.
        LeadOwnerDistributionHandler.markHandMove(Trigger.new, Trigger.oldMap);
    }
}
