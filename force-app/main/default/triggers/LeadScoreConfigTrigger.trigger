/**
 * [SCRUM-516] Config-Trigger: any change to the point values schedules ONE
 * async rebuild over the whole open-lead stock (AC2: "after such a change,
 * all open leads must show the new score" — without IT involvement).
 *
 * Config-trigger storm mitigation (design Governor section): the trigger is
 * bulkified — Marketing saving 10 rows in one pass enqueues ONE batch, not 10.
 * Points__c is required on every row, so "a row carries points" is true for
 * every saved row — including a neutralisation to 0, which DOES change scores
 * and therefore must rebuild. One executeBatch per trigger invocation.
 *
 * Delete needs no handling: the PO excluded delete (no delete in any PS;
 * neutralisation = 0 points).
 */
trigger LeadScoreConfigTrigger on Lead_Score_Config__c (after insert, after update) {
    if (Trigger.new == null || Trigger.new.isEmpty()) {
        return;
    }
    // A changed point value makes the per-transaction cache stale — drop it so
    // the rebuild below (and any loadOnce later in this transaction) re-reads.
    // Belt-and-braces in prod (each batch chunk resets statics anyway);
    // load-bearing for same-transaction config+rebuild flows (AC2).
    LeadScoreConfig.invalidate();
    try {
        Database.executeBatch(new LeadScoreRebuilder(),
                              LeadScoreRebuilder.DEFAULT_BATCH_SIZE);
    } catch (Exception e) {
        // AC3 hard rule: saving a config row must never die because of the
        // rebuild. The Rebuild button repairs the state manually.
        System.debug(LoggingLevel.WARN,
            'SCRUM-516 rebuild enqueue failed: ' + e.getMessage());
    }
}