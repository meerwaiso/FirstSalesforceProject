/**
 * [SCRUM-507] OpportunityCommissionHandler — writes the Commission_Event__c rows
 * that the 90-day clawback window (AC7) needs. ADR-6: the current state of an
 * Opportunity carries no cancellation or reduction DATE, and Field History
 * Tracking is not source-deployable on a standard object, so the event object is
 * the only way to make AC7 checkable at all.
 *
 * Two events are recognised on an after-update:
 *   Cancelled — the deal was won and is no longer won (stage moved away from
 *               Closed Won, or IsWon turned false)
 *   Reduced   — the deal is still won but its Amount went down
 *
 * DEVIATION FROM THE DESIGN, deliberate: the design has the trigger write an
 * event only when CloseDate is within the last 90 days. This handler writes the
 * event ALWAYS and lets CommissionStatementService apply the window instead.
 * Reason: T4 asks that "an event on day 91 after CloseDate produces no negative
 * line, day 89 does". If the trigger never wrote the day-91 event, that test
 * could only ever pass because the row was missing — it would not test the
 * window at all. Writing the event keeps the audit trail complete and makes the
 * window a rule the engine is accountable for.
 *
 * One event per affected rep: a deal with a 60/40 split produces two events, so
 * that each rep's clawback is booked on their own statement.
 *
 * Recursion: this handler only inserts Commission_Event__c rows and never writes
 * the Opportunity, so it cannot re-enter itself. The static guard covers the
 * path where CommissionSplitHandler.refreshDealFlags updates the same deal.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class OpportunityCommissionHandler {

    private static Boolean running = false;

    public static void handleWonDeals(List<Opportunity> newDeals, Map<Id, Opportunity> oldMap) {
        if (running || newDeals == null || newDeals.isEmpty()) {
            return;
        }
        running = true;

        try {
            Set<Id> changedIds = new Set<Id>();
            Map<Id, Opportunity> before = new Map<Id, Opportunity>();

            for (Opportunity n : newDeals) {
                Opportunity o = oldMap.get(n.Id);
                if (o == null) {
                    continue;
                }
                Boolean wasWon = wasWon(o);
                Boolean isWon = wasWon(n);
                Boolean stageChanged = isWon != wasWon;
                Boolean amountDropped =
                    isWon && n.Amount != null && o.Amount != null && n.Amount < o.Amount;

                if (stageChanged || amountDropped) {
                    changedIds.add(n.Id);
                    before.put(n.Id, o);
                }
            }

            if (changedIds.isEmpty()) {
                return;
            }

            // the reps affected, from the splits at event time
            Map<Id, List<Deal_Commission_Split__c>> splitsByDeal =
                new Map<Id, List<Deal_Commission_Split__c>>();
            for (Deal_Commission_Split__c s : [
                SELECT Opportunity__c, Rep__c
                FROM Deal_Commission_Split__c
                WHERE Opportunity__c IN :changedIds
            ]) {
                if (!splitsByDeal.containsKey(s.Opportunity__c)) {
                    splitsByDeal.put(s.Opportunity__c, new List<Deal_Commission_Split__c>());
                }
                splitsByDeal.get(s.Opportunity__c).add(s);
            }

            List<Commission_Event__c> events = new List<Commission_Event__c>();
            Map<Id, Opportunity> currentDeals = new Map<Id, Opportunity>();
            for (Opportunity n : newDeals) {
                if (changedIds.contains(n.Id)) {
                    currentDeals.put(n.Id, n);
                }
            }
            for (Id dealId : changedIds) {
                Opportunity n = currentDeals.get(dealId);
                if (n == null) {
                    continue;
                }
                Opportunity o = before.get(dealId);

                Boolean cancelled = !wasWon(n) && wasWon(o);
                String eventType = cancelled ? 'Cancelled' : 'Reduced';

                Decimal previous = o.Amount == null ? 0 : o.Amount;
                Decimal current = cancelled ? 0 : (n.Amount == null ? 0 : n.Amount);

                List<Deal_Commission_Split__c> reps = splitsByDeal.containsKey(dealId)
                    ? splitsByDeal.get(dealId)
                    : new List<Deal_Commission_Split__c>();

                for (Deal_Commission_Split__c s : reps) {
                    if (s.Rep__c == null) {
                        continue;
                    }
                    events.add(new Commission_Event__c(
                        Deal__c = dealId,
                        Rep__c = s.Rep__c,
                        Event_Type__c = eventType,
                        Previous_Amount__c = previous,
                        New_Amount__c = current
                    ));
                }
            }

            if (!events.isEmpty()) {
                insert events;
            }
        } finally {
            running = false;
        }
    }

    /** A deal counts as won when the platform flag or the stage says so. */
    private static Boolean wasWon(Opportunity o) {
        return o != null && (o.IsWon == true || o.StageName == 'Closed Won');
    }
}