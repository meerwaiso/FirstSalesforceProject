/**
 * [SCRUM-507] OpportunityCommissionTrigger — thin dispatcher (house pattern 504).
 * After update only: a cancellation or a reduction is a change of an existing
 * won deal, and the event timestamp has to be the moment it happened.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
trigger OpportunityCommissionTrigger on Opportunity (after update) {
    OpportunityCommissionHandler.handleWonDeals(Trigger.new, Trigger.oldMap);
}