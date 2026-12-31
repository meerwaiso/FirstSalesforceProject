/**
 * [SCRUM-578] Scheduler fuer den Employer-Change-Reconcile (nightly).
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-OBJEKTE, KEINE Metadata - der
 * CRON-Eintrag wird NICHT per Deploy angelegt und muss in der Org
 * gesetzt werden:
 *
 *   System.schedule('SCRUM-578 EmployerChangeReconcile', '0 30 5 * * ?',
 *                   new EmployerChangeReconcileScheduler());
 *
 * CRON-Vorschlag 05:30 - house-reserviert sind 03:00 (GroupRollup),
 * 04:00 (550-Proposal), 04:30 (553), 05:00 (577 Viability), 06:00
 * (OpportunityOverdue). OHNE diesen Schritt laeuft der Code deployed,
 * aber NIE (Haus 550).
 * Test-Org: Org-Step durch developer-agent; Prod-Org bei Release durch
 * @devops-agent.
 *
 * @author developer-agent
 * @date 2026-12-31
 */
global class EmployerChangeReconcileScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new EmployerChangeReconcileBatch(),
                                           200);
        System.debug('SCRUM-578 EmployerChangeReconcileScheduler: Batch '
            + 'gestartet, Id=' + batchId);
    }
}
