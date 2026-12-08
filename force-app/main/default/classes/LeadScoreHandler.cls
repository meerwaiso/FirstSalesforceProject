/**
 * [SCRUM-516] Trigger logic for LeadScoreTrigger (house form 476/487:
 * one trigger per concern, handler owns the logic, exceptions caught at the
 * LOWEST level so a lead save never dies because of scoring — AC3 hard rule).
 *
 * REASONING FOR THE RECURSION TERMINATION (no static guard needed):
 * computeForLeads writes ONLY Lead_Score__c / Lead_Score_Reason__c on fresh
 * sObjects. The resulting nested after-update firing sees NO change in the
 * relevant fields (Industry, LeadSource, NumberOfEmployees, Status) and no
 * conversion flip — so it does nothing and issues no further DML. Depth is
 * therefore exactly 2 by construction, not by a flag that could stick.
 *
 * AC4 exit detection uses oldMap (house proof: LeadCompanySizeCarry,
 * OpportunityFollowupMonitorTrigger): a lead that was ALREADY converted and
 * is edited again shows no flip and is skipped.
 *
 * @author developer-agent
 * @date 2026-12-08
 */
public without sharing class LeadScoreHandler {

    /** after insert: score every lead that comes in open (AC1/AC5). */
    public static void handleAfterInsert(List<Lead> newLeads) {
        List<Lead> open = new List<Lead>();
        for (Lead l : newLeads) {
            if (LeadScoreService.isOpen(l)) {
                open.add(l);
            }
        }
        if (open.isEmpty()) {
            return;
        }
        try {
            LeadScoreService.computeForLeads(open);
        } catch (Exception e) {
            // AC3 hard rule: the lead save must survive. The Rebuild button
            // repairs the state (design ADR-6).
            System.debug(LoggingLevel.WARN,
                'SCRUM-516 scoring skipped on insert: ' + e.getMessage());
        }
    }

    /**
     * after update:
     *  - exit (IsConverted false->true OR Status -> a closed status) AND the
     *    lead was open before -> clear score+reason (AC4);
     *  - a relevant field changed (Industry, LeadSource, NumberOfEmployees,
     *    Status) AND the lead is open again -> recompute (AC3), which also
     *    covers a reopen from 'Closed - Not Converted'.
     */
    public static void handleAfterUpdate(List<Lead> newLeads,
                                         Map<Id, Lead> oldMap) {
        List<Lead> exiting = new List<Lead>();
        List<Lead> recompute = new List<Lead>();
        for (Lead l : newLeads) {
            Lead old = oldMap.get(l.Id);
            if (old == null) {
                continue; // defensive: updates always carry oldMap
            }
            boolean wasOpen = LeadScoreService.isOpen(old);
            boolean isNowOpen = LeadScoreService.isOpen(l);
            boolean exited = wasOpen && !isNowOpen;
            if (exited) {
                exiting.add(l);
                continue;
            }
            if (isNowOpen && relevantChanged(old, l)) {
                recompute.add(l);
            }
        }
        if (exiting.isEmpty() && recompute.isEmpty()) {
            return;
        }
        try {
            // ONE service call: the service nulls the exited leads (AC4) and
            // recomputes the open ones (AC3) in the same bulkified write.
            List<Lead> all = new List<Lead>();
            all.addAll(exiting);
            all.addAll(recompute);
            LeadScoreService.computeForLeads(all);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN,
                'SCRUM-516 scoring skipped on update: ' + e.getMessage());
        }
    }

    /** The four score-relevant fields (design ADR-6.1). */
    private static Boolean relevantChanged(Lead oldL, Lead newL) {
        return oldL.Industry != newL.Industry
            || oldL.LeadSource != newL.LeadSource
            || oldL.NumberOfEmployees != newL.NumberOfEmployees
            || oldL.Status != newL.Status;
    }
}