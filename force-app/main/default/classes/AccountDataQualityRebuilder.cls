/**
 * [SCRUM-529] Backfill + full recompute of the account data quality score
 * (house Rebuilder pattern LeadScoreRebuilder/CaseOpenCountRebuilder):
 *   - Database.Batchable, Stateful, without sharing
 *   - QueryLocator over the WHOLE account stock (no LastModified filter)
 *   - chunks of 200, each chunk calls the ONE bulkified service call
 *     -> a single definition of "score", no duplicated logic, no drift
 *   - idempotent and repeatable: the same class serves the go-live backfill
 *     (Test-Org now, Prod at release), the post-weight-change recompute
 *     (already enqueued by DataQualityConfigTrigger) and manual repair
 *
 * The SELECT carries EVERY field the service reads (Industry, Website, Phone,
 * Street, City, PostalCode, Country + the two written fields) — a QueryLocator
 * row only has the queried fields (house lesson SCRUM-516: selecting Id alone
 * made the service hit "SObject row was retrieved via SOQL without querying
 * the requested field").
 *
 * Start: Anonymous Apex (Database.executeBatch(new AccountDataQualityRebuilder(), 200))
 * or AccountDataQualityRebuilder.startRebuild(). No run-log object (design
 * specifies none); the batch id is returned by startRebuild() and visible in
 * Setup > Apex Jobs.
 *
 * @author developer-agent
 * @date 2026-12-14
 */
public without sharing class AccountDataQualityRebuilder
        implements Database.Batchable<SObject>, Database.Stateful {

    /** Batch size (accounts per chunk). 200 = house default (SCRUM-367). */
    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** Accounts processed across all chunks (Stateful survives chunks). */
    private Integer processed;

    /** Production constructor: standard chunk size. */
    public AccountDataQualityRebuilder() {
        this.processed = 0;
    }

    /**
     * Anonymous Apex / future Custom Button (sforce.apex.execute).
     *
     * @return the batch job id (String, 18 chars)
     */
    public static String startRebuild() {
        return Database.executeBatch(new AccountDataQualityRebuilder(),
                                     DEFAULT_BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        String soql = 'SELECT Id, Industry, Website, Phone, BillingStreet,'
            + ' BillingCity, BillingPostalCode, BillingCountry,'
            + ' Data_Quality_Score__c, Data_Quality_Luecken__c FROM Account';
        return Database.getQueryLocator(soql);
    }

    public void execute(Database.BatchableContext ctx, List<Account> scope) {
        // Exactly the existing bulkified service call — one definition of
        // "score" (house SCRUM-367: no duplicated logic, no drift).
        AccountDataQualityService.computeForAccounts(scope);
        processed += scope.size();
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-529 AccountDataQualityRebuilder finished: '
            + processed + ' accounts.');
    }
}