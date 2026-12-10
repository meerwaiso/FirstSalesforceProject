/**
 * [SCRUM-521] Config-Trigger on Key_Account_Threshold__c (house SCRUM-516
 * LeadScoreConfigTrigger pattern 1:1).
 *
 * - after insert: SINGLE-RECORD convention — a second config row is
 *   rejected with a German addError (the threshold is ONE global value,
 *   PO decision). The first row also schedules the reeval batch, so the
 *   marking appears immediately (AC: "threshold change updates the
 *   markings without IT involvement" — creating the threshold is a change).
 * - after update: only when Threshold_Won_Revenue__c actually changed —
 *   drop the per-transaction cache, then ONE executeBatch per trigger
 *   invocation (storm mitigation, house 516), wrapped in try/catch: a
 *   failed reeval must NEVER kill saving the config.
 * - delete needs no handling: no PS grants delete; a missing config row
 *   means loadFailed/loadOnce null -> the marking step is skipped, stored
 *   values stay untouched.
 */
trigger KeyAccountThresholdConfigTrigger on Key_Account_Threshold__c (
    after insert, after update
) {
    if (Trigger.isInsert) {
        // Single-record convention: block any insert while a row exists,
        // and block multi-row inserts in one DML outright.
        Integer existing = [SELECT COUNT() FROM Key_Account_Threshold__c];
        if (Trigger.new.size() > 1 || existing > Trigger.new.size()) {
            for (Key_Account_Threshold__c row : Trigger.new) {
                row.addError('Es gibt nur einen globalen Schwellenwert. '
                    + 'Bitte den bestehenden Wert bearbeiten statt einen '
                    + 'zweiten anzulegen.');
            }
            return;
        }
    }

    Boolean thresholdChanged = false;
    if (Trigger.isUpdate) {
        for (Key_Account_Threshold__c row : Trigger.new) {
            Key_Account_Threshold__c old = Trigger.oldMap.get(row.Id);
            if (old != null
                && old.Threshold_Won_Revenue__c != row.Threshold_Won_Revenue__c) {
                thresholdChanged = true;
                break;
            }
        }
        if (!thresholdChanged) {
            return;
        }
    }

    // Cache drop so a same-transaction read (rollup service) re-reads.
    GroupThresholdConfig.invalidate();

    // ONE batch per trigger invocation (house 516 storm mitigation).
    // A failed reeval must never kill saving the config (AC hard rule).
    try {
        Database.executeBatch(new GroupThresholdReevalBatch(),
                              GroupThresholdReevalBatch.DEFAULT_BATCH_SIZE);
    } catch (Exception e) {
        System.debug(LoggingLevel.WARN,
            'SCRUM-521 reeval enqueue failed: ' + e.getMessage());
    }
}