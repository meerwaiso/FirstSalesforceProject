// [SCRUM-487] The single entry point for automatic Lead-owner distribution
// (ADR-1). House shape: LeadDuplicateGuard / LeadCompanySizeCarry.
//
// WHY ONE TRIGGER FOR BOTH HALVES: the beforeInsert half assigns the owner
// (AC1-AC10), the beforeUpdate half marks a hand move (AC13) — one trigger,
// because SCRUM-459 proved a second beforeUpdate would have to re-fire the
// assignment for its writes to carry, and a half that fires late cannot see
// the owner change any more.
//
// ORDERING MEASURED IN THIS ORG: a beforeUpdate that fires BEFORE the
// assignment writes its values is useless. AC13 is therefore NOT delegated to
// a generic handover trigger: this class owns both halves and fires last, in
// one place.
//
// AC3 HARD RULE (an import must never fail because of the distribution, and
// SCRUM-449 showed what happens when it does not hold): every exception is
// caught at the LOWEST level. A trigger that rethrows fails the imported
// records themselves — 17/17 components green and 0 of 13 records flagged was
// the old failure mode.
//
// @author developer-agent
// @date 2026-11-29
@Testable
public void onLeadInsert(QualifiedSObject newLeads) {
    LeadOwnerDistributionHandler.assignOnInsert(newLeads);
}

@Testable
public void onLeadUpdate(QualifiedSObject newLeads,
                         Map<Id, QualifiedSObject> oldSObjectMap) {
    LeadOwnerDistributionHandler.markHandMove(newLeads, oldSObjectMap);
}
