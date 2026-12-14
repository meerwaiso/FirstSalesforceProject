/**
 * [SCRUM-529] Config-Trigger: any change to the weight values schedules ONE
 * async rebuild over the whole account stock (AC: "der Score muss sich von
 * selbst aktualisieren"; a weight change must re-score everything without IT).
 *
 * 1:1 house form SCRUM-516 LeadScoreConfigTrigger: invalidate the
 * per-transaction cache first (the rebuild and any later loadOnce in this
 * transaction must see the NEW values), then Database.executeBatch in a
 * try/catch — saving a config row must never die because of the rebuild
 * (repair = Rebuilder via Anonymous Apex). Bulkified: one batch per trigger
 * invocation, not per row.
 */
trigger DataQualityConfigTrigger on Data_Quality_Config__c (after insert, after update) {
    AccountDataQualityService.invalidate();
    try {
        Database.executeBatch(new AccountDataQualityRebuilder(),
                              AccountDataQualityRebuilder.DEFAULT_BATCH_SIZE);
    } catch (Exception e) {
        System.debug(LoggingLevel.WARN,
            'SCRUM-529 rebuild enqueue failed: ' + e.getMessage());
    }
}