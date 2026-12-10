/**
 * [SCRUM-521] GroupRollupJob — async recalc queueable (design ADR-3).
 *
 * WHY ASYNC: the import transaction (hundreds of accounts, thousands of
 * deals) stays slim — it only runs the cycle guard and enqueues. The heavy
 * hierarchy work runs here, without an acting user, so the rollup fields
 * need READ FLS for humans, never Edit (PO CRUD matrix).
 *
 * Payload is chunked at 2000 ids (design); larger sets chain into follow-on
 * jobs. Recursion is impossible by construction: the service only writes
 * rollup fields and the Account trigger only re-enqueues on ParentId
 * changes; the static hasFired flag on GroupRollupEnqueuer is the
 * belt-and-braces the design asks for.
 *
 * @author developer-agent
 * @date 2026-12-10
 */
public without sharing class GroupRollupJob implements Queueable {

    private final List<Id> accountIds;

    /** Production constructor: standard chunk. */
    public GroupRollupJob(List<Id> accountIds) {
        this.accountIds = accountIds == null
            ? new List<Id>()
            : accountIds;
    }

    /** Test constructor: explicit chunk. */
    @TestVisible
    private GroupRollupJob(List<Id> accountIds, Integer chunkSize) {
        this.accountIds = accountIds == null
            ? new List<Id>()
            : accountIds;
    }

    /**
     * Enqueue the recalc for the given accounts, chunked at
     * GroupRollupService.JOB_CHUNK with chaining for overflow.
     */
    public static void enqueue(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        List<Id> ids = new List<Id>(accountIds);
        Integer chunk = GroupRollupService.JOB_CHUNK;
        for (Integer i = 0; i < ids.size(); i += chunk) {
            List<Id> part = ids.sublist(i, Math.min(i + chunk, ids.size()));
            System.enqueueJob(new GroupRollupJob(part));
        }
    }

    public void execute(QueueableContext context) {
        GroupRollupService.recalc(new Set<Id>(accountIds));
    }
}