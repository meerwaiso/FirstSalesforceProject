/**
 * SCRUM-564 Product Recall: thread-scoped bypass for the system write paths
 * (RecallScopeService, RecallContactHandler, RecallResolutionHandler,
 * RecallDeadlineService).
 *
 * The trigger guards on Recall__c / Recall_Customer__c / Affected_Device__c /
 * Device_Customer_History__c reject user writes; the mechanism itself must
 * still be able to write its system fields (RCU status/flags/counters, ADP
 * status, history rows, account danger flag). House shape:
 * CommissionLockGuard.begin()/clear() (SCRUM-507).
 *
 * begin()/clear() are always paired in a try/finally by the callers, so a
 * failing system write can never leave the bypass stuck on for the rest of
 * the transaction.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class RecallSystemGuard {

    private static Boolean bypassed = false;

    public static void begin() {
        bypassed = true;
    }

    public static void clear() {
        bypassed = false;
    }

    public static Boolean isBypassed() {
        return bypassed;
    }
}
