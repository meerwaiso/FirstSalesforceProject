/**
 * [SCRUM-521] GroupRollupNightlyBatch — ADR-4 (design Rev 2): the nightly
 * full recalculation. "Last twelve months" is a moving window
 * (cutoff = Date.today().addMonths(-12)): deals leave it WITHOUT any record
 * event, so a marking taken yesterday can be wrong today. This batch walks
 * ALL accounts and runs the same GroupRollupService.recalc the triggers
 * enqueue — write-only-on-change keeps reruns quiet, and a group whose
 * deals all fell out of the window loses its marking (AC 6b/14).
 *
 * Scheduled nightly at 03:00 (CRON 0 0 3 * * ? — 02:00 SCRUM-388 and 06:00
 * OpportunityOverdue are house-reserved slots) by
 * GroupRollupNightlyScheduler. System.schedule is an ORG step: Test-Org =
 * developer-agent (done with this commit), Prod-Org = devops-agent at
 * release time.
 *
 * SYSTEM_MODE (Rev 2 §4): the QueryLocator and every rollup write run
 * regardless of the acting/enqueuing user's FLS.
 *
 * Batch size 2000 (house full-scan precedent, LeadScoreRebuilder): each
 * chunk re-runs the subtree BFS for its accounts, and larger chunks mean
 * less overlap between consecutive scopes on deep hierarchies.
 *
 * @author developer-agent
 * @date 2026-12-10
 */
// House shape (AccountReactivationBatch): Batchable<SObject> — a
// Database.QueryLocator is Iterable<SObject> and does NOT satisfy
// Iterable<Account> (measured: deploy error 2026-12-10).
public without sharing class GroupRollupNightlyBatch
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 2000;

    private Integer processed = 0;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // SYSTEM_MODE: the starter (scheduler = no user, or CLI user) may
        // hold no FLS on anything; SELECT Id is standard but the overload
        // is the house pattern (DecisionMakerBackfillBatch).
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

    public void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-521 nightly recalc finished, accounts processed='
            + processed);
    }
}
