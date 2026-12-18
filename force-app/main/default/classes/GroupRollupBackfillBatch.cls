/**
 * [SCRUM-538] GroupRollupBackfillBatch — the ONE-TIME go-live seeding of
 * every existing account (ADR-11).
 *
 * Full scan of ALL accounts (SYSTEM_MODE QueryLocator, house form from
 * AccountReactivationBatch / GroupRollupNightlyBatch: Batchable<SObject>),
 * chunks of 50 (design ADR-11 wording; the service's own DML chunk is 50
 * as well), each chunk delegating to GroupRollupService.recalc — the same
 * single definition of the figures the triggers and the nightly use.
 * Idempotent + write-only-on-change: reruns stay quiet, and the batch is
 * safe to run again after the data team loads the real hierarchies.
 *
 * SIDE-EFFECT DUTIES (ADR-11, each proven by SCRUM538_BackfillTest):
 *  1. Trigger collateral: an account update runs ALL four Account triggers
 *     (AccountLockGuard, AccountDataQualityTrigger,
 *     CustomerDuplicateGuardTrigger, GroupRollupTrigger). The snapshot test
 *     proves a guarded account's foreign fields survive the backfill DML.
 *  2. No notifications: the rollup sends no mail and no flow/workflow fires
 *     on this strand (Limits.getEmailInvocations delta-assert in the test;
 *     getEmailNotifications does NOT exist on this org's Limits — measured
 *     2026-12-18, compile error "Method does not exist").
 *  3. No field-history entry: history tracking is OFF on every rollup
 *     field (read-back before deploy, evidence in the notizen).
 *  4. "Not recently changed by a user" is NOT platform-buildable (every
 *     Apex DML stamps LastModifiedById — ADR-11.4, PO rewording 24738):
 *     the run must execute as the named TECHNICAL backfill user (never the
 *     account owner) and outside core business hours — an ORG step
 *     (@devops-agent at release), not code.
 *
 * @author developer-agent
 * @date 2026-12-18
 */
// House shape: Batchable<SObject> — a Database.QueryLocator is
// Iterable<SObject> and does NOT satisfy Iterable<Account> (measured
// 2026-12-10, SCRUM-521).
public without sharing class GroupRollupBackfillBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    /** Design ADR-11: chunks of 50. */
    public static final Integer DEFAULT_BATCH_SIZE = 50;

    private final Integer batchSize;
    private Integer processed = 0;

    public GroupRollupBackfillBatch() {
        this(DEFAULT_BATCH_SIZE);
    }

    public GroupRollupBackfillBatch(Integer batchSize) {
        this.batchSize = (batchSize == null)
            ? DEFAULT_BATCH_SIZE : batchSize;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // SYSTEM_MODE: the runner (technical user via CLI/scheduler) may
        // hold no FLS on anything — the backfill must seed EVERY account.
        return Database.getQueryLocator(
            'SELECT Id FROM Account', AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        Set<Id> ids = new Set<Id>();
        for (Account a : scope) {
            ids.add(a.Id);
        }
        GroupRollupService.recalc(ids);
        processed += scope.size();
    }

    public Integer getProcessed() {
        return processed;
    }

    public void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-538 backfill finished, accounts processed=' + processed);
    }
}