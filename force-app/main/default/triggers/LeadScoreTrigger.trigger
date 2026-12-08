/**
 * [SCRUM-516] Lead-Trigger: scores open leads on insert, recomputes on
 * relevant-field changes, clears on exit (conversion/disqualification).
 * House form 476/487: one trigger per concern, handler owns the logic,
 * exceptions caught at the LOWEST level (AC3 hard rule — a lead save never
 * dies because of scoring). Coexists with LeadDuplicateGuard (before i/u),
 * LeadOwnerDistribution (before i/u) and LeadCompanySizeCarry (after update,
 * different fields/object). Handler: LeadScoreHandler.
 */
trigger LeadScoreTrigger on Lead (after insert, after update) {
    if (Trigger.isInsert) {
        LeadScoreHandler.handleAfterInsert(Trigger.new);
    } else if (Trigger.isUpdate) {
        LeadScoreHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}