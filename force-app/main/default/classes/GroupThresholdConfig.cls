/**
 * [SCRUM-521] GroupThresholdConfig — per-transaction cache of the single
 * global threshold value (house SCRUM-516 LeadScoreConfig loadOnce() form).
 *
 * Read once per transaction, never per record. The reeval batch and the
 * rollup service run over hundreds of accounts; the threshold is one value.
 *
 * Failure is visible, not fatal (house ADR-8): an unreadable config sets
 * loadFailed; callers then SKIP the marking step instead of crashing — the
 * revenue fields stay untouched and the state is repairable by re-saving
 * the threshold (KeyAccountThresholdConfigTrigger re-enqueues the batch).
 *
 * Sharing: Key_Account_Threshold__c is ReadWrite (house config objects);
 * record visibility is not the issue, field FLS is — and it DOES bite:
 * under API 67 (Rev 2 §4) a Queueable runs in the ENQUEUING user's
 * context, so the config query carries WITH SYSTEM_MODE — a Read-FLS-only
 * user must still get the threshold (otherwise the marking step would be
 * skipped for exactly the users AC 8 exercises).
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public without sharing class GroupThresholdConfig {

    /** The global threshold in corporate currency (Test-Org is single-currency). */
    public static Decimal threshold;

    /** True once loadOnce() ran in this transaction. */
    public static Boolean loaded = false;

    /** True when the config row could not be read (FLS or missing row). */
    public static Boolean loadFailed = false;

    private GroupThresholdConfig() {}

    /** Load the threshold once per transaction; never per record. */
    public static void loadOnce() {
        if (loaded) {
            return;
        }
        loaded = true;
        threshold = null;
        loadFailed = false;
        try {
            for (Key_Account_Threshold__c row :
                    [SELECT Threshold_Won_Revenue__c
                     FROM Key_Account_Threshold__c
                     WITH SYSTEM_MODE
                     LIMIT 1]) {
                threshold = row.Threshold_Won_Revenue__c;
            }
        } catch (Exception e) {
            loadFailed = true;
        }
    }

    /** Drop the cache so the next loadOnce() re-reads (config changed). */
    public static void invalidate() {
        loaded = false;
        threshold = null;
        loadFailed = false;
    }
}