/**
 * [SCRUM-521] GroupThresholdReevalBatch — full-scan re-evaluation of the
 * key-account-group marking after the threshold changed (design ADR-2,
 * house SCRUM-516 LeadScoreRebuilder pattern 1:1).
 *
 * WHY A FULL SCAN: the threshold is one global value; changing it flips
 * the comparison for every group at once. The revenue sums themselves do
 * NOT change — only Percent_of_Threshold__c and Is_Key_Account_Group__c
 * are recomputed, from the stored Group_Won_Revenue_12M__c. That keeps
 * the batch cheap (no opportunity aggregation) and idempotent.
 *
 * House rules honoured:
 *  - Database.Batchable, without sharing, QueryLocator over ALL accounts
 *  - chunks of 200 (house default), write-only-on-change (house 507) so
 *    repeated runs stay quiet
 *  - ONE executeBatch per config-trigger invocation (storm mitigation,
 *    house 516); the trigger wraps this in try/catch so a failed reeval
 *    can never kill saving the config
 *  - static startReeval() for manual repair (Custom Button / Anonymous
 *    Apex), same shape as LeadScoreRebuilder.startRebuild()
 *
 * Marking is skipped entirely when the config is unreadable or the
 * threshold is null/0 (GroupThresholdConfig.loadFailed / null): stored
 * values stay untouched instead of being zeroed.
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public without sharing class GroupThresholdReevalBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    /** Batch size (accounts per chunk). 200 = house default (SCRUM-367/516). */
    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** Accounts processed across all chunks (Stateful survives chunks). */
    private Integer processed;

    /** Accounts whose marking flipped in this run. */
    private Integer flipped;

    /** Production constructor: standard chunk size. */
    public GroupThresholdReevalBatch() {
        this.processed = 0;
        this.flipped = 0;
    }

    /**
     * No-code trigger (Custom Button, sforce.apex.execute) and Anonymous Apex.
     *
     * @return the batch job id (String, 18 chars)
     */
    public static String startReeval() {
        return Database.executeBatch(new GroupThresholdReevalBatch(),
                                     DEFAULT_BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        // The SELECT must carry every field execute() reads (house 516:
        // a QueryLocator row only has the queried fields).
        // SYSTEM_MODE (design Rev 2 §4, API 67 user mode): the batch may be
        // started/enqueued by a user whose FLS does not reach the figure
        // fields — house precedent DecisionMakerBackfillBatch.
        return Database.getQueryLocator(
            'SELECT Id, Group_Won_Revenue_12M__c, Is_Key_Account_Group__c, '
            + 'Percent_of_Threshold__c FROM Account',
            AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext ctx, List<Account> scope) {
        GroupThresholdConfig.loadOnce();
        Boolean markingEnabled = !GroupThresholdConfig.loadFailed
            && GroupThresholdConfig.threshold != null
            && GroupThresholdConfig.threshold > 0;
        if (!markingEnabled) {
            processed += scope.size();
            return;
        }
        Decimal threshold = GroupThresholdConfig.threshold;

        List<Account> toUpdate = new List<Account>();
        for (Account a : scope) {
            Decimal gw = a.Group_Won_Revenue_12M__c == null
                ? 0
                : a.Group_Won_Revenue_12M__c;
            Account upd = new Account(Id = a.Id);
            Boolean dirty = false;

            Decimal pct = (gw / threshold * 100)
                .setScale(1, System.RoundingMode.HALF_UP);
            Decimal curPct = a.Percent_of_Threshold__c == null
                ? 0
                : a.Percent_of_Threshold__c;
            if (curPct.setScale(1) != pct.setScale(1)) {
                upd.Percent_of_Threshold__c = pct;
                dirty = true;
            }
            Boolean flag = gw > threshold;
            if (a.Is_Key_Account_Group__c != flag) {
                upd.Is_Key_Account_Group__c = flag;
                flipped++;
                dirty = true;
            }
            if (dirty) {
                toUpdate.add(upd);
            }
        }
        processed += scope.size();

        if (!toUpdate.isEmpty()) {
            // SYSTEM_MODE (Rev 2 §4): the update lands regardless of the
            // acting user's Read-only FLS on the marking fields.
            for (Database.SaveResult r :
                    Database.update(toUpdate, false, AccessLevel.SYSTEM_MODE)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.WARN,
                        'SCRUM-521 reeval update failed: ' + r.getErrors());
                }
            }
        }
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-521 GroupThresholdReevalBatch finished: ' + processed
            + ' accounts, ' + flipped + ' markings flipped.');
    }
}