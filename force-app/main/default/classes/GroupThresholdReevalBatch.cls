/**
 * [SCRUM-521] GroupThresholdReevalBatch — re-evaluation of the
 * key-account-group marking after the threshold changed (design ADR-2,
 * house SCRUM-516 LeadScoreRebuilder pattern: full-scan QueryLocator +
 * static startReeval()).
 *
 * WHY DELEGATE TO GroupRollupService.recalc (Rev 2 rewrite): under the
 * Rev 2 semantics each account's Group_Won_Revenue_12M__c holds its OWN
 * subtree sum — the group total lives on the root. Marking compares the
 * ROOT's group total against the threshold, so the former "recompute the
 * marking from the stored Group_Won" approach compared every member's own
 * subtree figure instead — measured red in Test-Org (ac6a: the child of a
 * 1500-marked group got unmarked because its own 500 < 1200). The
 * delegation keeps the marking logic in ONE place; recalc is
 * write-only-on-change (house 507), so a threshold edit — which changes
 * no figures — runs quiet.
 *
 * House rules honoured:
 *  - Database.Batchable, without sharing, QueryLocator over ALL accounts
 *  - chunks of 200 (house default), ONE executeBatch per config-trigger
 *    invocation (storm mitigation, house 516); the trigger wraps this in
 *    try/catch so a failed reeval can never kill saving the config
 *  - static startReeval() for manual repair (Custom Button / Anonymous
 *    Apex), same shape as LeadScoreRebuilder.startRebuild()
 *  - ADR-8: a recalc failure is logged (WARN) but never kills the batch
 *
 * When the config is unreadable or the threshold is null/0, recalc skips
 * marking entirely (GroupThresholdConfig.loadFailed / null): stored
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

    /** Production constructor: standard chunk size. */
    public GroupThresholdReevalBatch() {
        this.processed = 0;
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
        // Only the Id is needed — recalc resolves roots, figures and the
        // threshold on its own. SYSTEM_MODE (design Rev 2 §4, API 67 user
        // mode): the batch may be started/enqueued by a user whose FLS does
        // not reach the figure fields — house precedent
        // DecisionMakerBackfillBatch.
        return Database.getQueryLocator(
            'SELECT Id FROM Account',
            AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext ctx, List<Account> scope) {
        Set<Id> ids = new Set<Id>();
        for (Account a : scope) {
            ids.add(a.Id);
        }
        processed += ids.size();
        if (ids.isEmpty()) {
            return;
        }
        try {
            // Single source of truth: figures (write-only-on-change) and
            // the root-based marking in one pass.
            GroupRollupService.recalc(ids);
        } catch (Exception e) {
            // ADR-8: failure is visible, not fatal — the batch survives and
            // the failure is logged for the next repair run.
            System.debug(LoggingLevel.WARN,
                'SCRUM-521 reeval recalc failed for ' + ids.size()
                + ' accounts: ' + e.getMessage());
        }
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-521 GroupThresholdReevalBatch finished: ' + processed
            + ' accounts re-evaluated (delegated to GroupRollupService.recalc).');
    }
}