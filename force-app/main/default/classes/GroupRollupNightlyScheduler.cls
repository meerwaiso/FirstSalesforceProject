/**
 * [SCRUM-521] GroupRollupNightlyScheduler — nightly full recalc (ADR-4,
 * design Rev 2). Starts only the batch, no own logic (house
 * AccountReactivationScheduler shape).
 *
 * CRON: 0 0 3 * * ?  (daily 03:00). 02:00 is SCRUM-388 AccountReactivation,
 * 06:00 OpportunityOverdue — both house-reserved.
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-
 * Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt werden:
 *
 *   System.schedule('SCRUM-521 GroupRollupNightly', '0 0 3 * * ?',
 *                   new GroupRollupNightlyScheduler());
 *
 * Test-Org: Org-Step durch developer-agent (dieser Commit). Prod-Org:
 * Org-Step bei Release durch @devops-agent. OHNE diesen Schritt laeuft der
 * Code deployed, aber NIE.
 *
 * @author developer-agent
 * @date 2026-12-10
 */
global class GroupRollupNightlyScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new GroupRollupNightlyBatch(),
                                           GroupRollupNightlyBatch.DEFAULT_BATCH_SIZE);
        System.debug('SCRUM-521 GroupRollupNightlyScheduler: Batch gestartet, Id='
                     + batchId);
    }
}
