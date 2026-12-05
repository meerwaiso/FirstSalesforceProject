/**
 * [SCRUM-506] DecisionMakerBackfillBatch — one-shot AC9 backfill + self-heal.
 *
 * Two uses (design §Components-8):
 *   (a) the ONE-TIME backfill after deploy (AC9: "existing open deals reflect
 *       their true decision-maker status from go-live") — Org-Setup S3:
 *         Database.executeBatch(new DecisionMakerBackfillBatch());
 *   (b) operational fix if a DecisionMakerRecomputeQueueable job ever fails
 *       (AsyncApexJob red): re-running this batch recomputes every open deal.
 *
 * There is NO scheduler for 506 (no time-based rule, ADR-9) — unlike 505,
 * nothing advances with time alone; every state change fires a path.
 *
 * Chunking: start() hands the platform its own batches; execute() delegates
 * to DecisionMakerService (single source of truth for the rules).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
global without sharing class DecisionMakerBackfillBatch implements Database.Batchable<SObject> {

    global Database.QueryLocator start(Database.BatchableContext bc) {
        // AccessLevel.SYSTEM_MODE (verified overload getQueryLocator(sObject[],
        // System.AccessLevel)): the batch starter (CLI user) has no FLS on the
        // three indicator fields; from API 67.0 the default is user context.
        return Database.getQueryLocator([
            SELECT Id, StageName, IsClosed, Amount,
                   Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c
            FROM Opportunity
            WHERE IsClosed = false
        ], AccessLevel.SYSTEM_MODE);
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        Set<Id> ids = new Set<Id>();
        for (SObject s : scope) {
            ids.add(s.Id);
        }
        DecisionMakerService.recomputeForOppIds(ids);
    }

    global void finish(Database.BatchableContext bc) {
        // No logic — read-back is the Org-Setup S3 SOQL count, not a job here.
    }
}