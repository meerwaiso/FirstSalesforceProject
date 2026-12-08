/**
 * [SCRUM-516] Backfill + full recompute of the lead score (ADR-8, house
 * Rebuilder pattern CaseOpenCountRebuilder/SCRUM-367):
 *   - Database.Batchable, without sharing
 *   - QueryLocator over the WHOLE open-lead stock (no LastModified filter)
 *   - chunks of 200, each chunk calls the ONE bulkified service call
 *     -> a single definition of "score", no duplicated logic, no drift
 *   - idempotent and repeatable: the same class serves AC5 backfill (Test-Org
 *     now, Prod at release), the AC2 recompute fallback and manual repair
 *
 * No run-log object (unlike SCRUM-367): the design specifies no log for 516;
 * the batch id is returned to the button's alert and visible in Setup > Apex
 * Jobs. Start is via the Custom Button "Lead-Score zurueckrechnen"
 * (sforce.apex.execute) or Anonymous Apex.
 *
 * @author developer-agent
 * @date 2026-12-08
 */
public without sharing class LeadScoreRebuilder
        implements Database.Batchable<SObject>, Database.Stateful {

    /** Batch size (leads per chunk). 200 = house default (SCRUM-367). */
    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** Leads processed across all chunks (Stateful survives chunk boundaries). */
    private Integer processed;

    /** Production constructor: standard chunk size. */
    public LeadScoreRebuilder() {
        this.processed = 0;
    }

    /**
     * No-code trigger (Custom Button, sforce.apex.execute) and Anonymous Apex.
     *
     * @return the batch job id (String, 18 chars)
     */
    public static String startRebuild() {
        return Database.executeBatch(new LeadScoreRebuilder(), DEFAULT_BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        // The WHOLE open-lead stock: IsConverted=false and not disqualified.
        // Closed leads keep their nulled score (AC4) and are not rescanned.
        // The SELECT must carry EVERY field computeForLeads/isOpen/signals
        // read (IsConverted, Status, Industry, LeadSource, NumberOfEmployees)
        // — a QueryLocator row only has the queried fields, so selecting Id
        // alone made isOpen hit "SObject row was retrieved via SOQL without
        // querying the requested field: Lead.IsConverted" (measured red in
        // Test-Org 2026-12-08). Same field list as LeadScoreService.recomputeAll.
        String soql = 'SELECT Id, IsConverted, Status, Industry, LeadSource,'
            + ' NumberOfEmployees FROM Lead WHERE IsConverted = false'
            + ' AND Status != \'Closed - Converted\''
            + ' AND Status != \'Closed - Not Converted\'';
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext ctx, List<Lead> scope) {
        // Exactly the existing bulkified service call — one definition of
        // "score" (house SCRUM-367: no duplicated logic, no drift).
        LeadScoreService.computeForLeads(scope);
        processed += scope.size();
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-516 LeadScoreRebuilder finished: ' + processed + ' leads.');
    }
}