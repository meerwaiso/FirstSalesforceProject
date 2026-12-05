/**
 * [SCRUM-505] OpportunityStallBatch — one-time backfill + manual re-run tool.
 *
 * Two uses (design §Apex-4):
 *   (a) the ONE-TIME backfill after deploy (AC8: "every pre-existing open
 *       deal ... evaluated immediately; one already over its limit is marked
 *       stalled without manual action") — Org-Setup S3:
 *         Database.executeBatch(new OpportunityStallBatch());
 *   (b) manual re-run tool after a bulk data fix.
 *
 * The nightly scheduler does NOT use the batch (house rule: the scheduler
 * starts the service, it holds no logic) — it calls recomputeAll() directly.
 *
 * Chunking: start() hands the platform its own batches; execute() delegates
 * the rule evaluation and the chunked DML to OpportunityStallService
 * (single source of truth for the rules).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
global class OpportunityStallBatch implements Database.Batchable<SObject> {

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, StageName, IsClosed, LastStageChangeDate, CreatedDate,
                   Is_Stalled__c, Is_Early_Warning__c
            FROM Opportunity
            WHERE IsClosed = false
        ]);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        OpportunityStallService.recomputeScope((List<Opportunity>) scope);
    }

    global void finish(Database.BatchableContext bc) {
        // No logic — read-back is the Org-Setup S3 SOQL count, not a job here.
    }
}
