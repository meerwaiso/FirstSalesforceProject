/**
 * [SCRUM-507] CommissionStatementRebuilder — the monthly generation run.
 * Shape = AccountLastContactRebuilder (SCRUM-504 house template): Batchable over
 * the reps, chunk 200, runOnce(), finish = no-op.
 *
 * Scope: every rep that has at least one deal split. A rep without splits earns
 * nothing, and creating an empty statement for them would put a 0,00 row in front
 * of the manager for approval — noise, not information.
 *
 * Idempotent by construction: the statement is upserted on the unique
 * Rep_Period_Key__c, so a second run for the same rep and month updates the same
 * row instead of creating another one (T1/AC12).
 *
 * Registration is an ORG STEP, not a deploy — scheduled jobs are runtime objects:
 *   System.schedule('SCRUM-507 Commission monthly', '0 0 4 1 * ?',
 *                   new CommissionStatementScheduler());
 * See CommissionStatementScheduler for the slot reasoning.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class CommissionStatementRebuilder
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    private final Date monthStart;

    public CommissionStatementRebuilder(Date monthStart) {
        this.monthStart = (monthStart == null ? Date.today() : monthStart).toStartOfMonth();
    }

    /**
     * Runs the generation for the month that starts at monthFirst.
     *
     * @return the batch id, or null when no rep has splits to calculate
     */
    public static String runOnce(Date monthFirst) {
        Date monthStart = (monthFirst == null ? Date.today() : monthFirst).toStartOfMonth();
        if (repsWithSplits().isEmpty()) {
            return null;
        }
        return Database.executeBatch(new CommissionStatementRebuilder(monthStart), DEFAULT_BATCH_SIZE);
    }

    /**
     * The reps that have at least one split — the calculation scope.
     * A SOQL bind only accepts a variable, never a method call, so the set is
     * resolved here and passed into the QueryLocator as a local.
     */
    private static Set<Id> repsWithSplits() {
        Set<Id> reps = new Set<Id>();
        for (Deal_Commission_Split__c s : [
            SELECT Rep__c FROM Deal_Commission_Split__c WHERE Rep__c != null
        ]) {
            reps.add(s.Rep__c);
        }
        return reps;
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        Set<Id> reps = repsWithSplits();
        if (reps.isEmpty()) {
            // an empty locator is legal and runs zero batches
            return Database.getQueryLocator('SELECT Id FROM User WHERE Id != null LIMIT 0');
        }
        return Database.getQueryLocator('SELECT Id FROM User WHERE Id IN :reps');
    }

    public void execute(Database.BatchableContext ctx, List<User> scope) {
        Set<Id> repIds = new Set<Id>();
        for (User u : scope) {
            repIds.add(u.Id);
        }
        CommissionStatementService.calculate(repIds, monthStart);
    }

    public void finish(Database.BatchableContext ctx) {}
}