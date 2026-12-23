/**
 * [SCRUM-553] DemoReservationScheduler — nightly watch (AC7 + AC8). Starts
 * both reservation batches, no own logic (house GroupRollupNightlyScheduler
 * shape).
 *
 * CRON: 0 30 4 * * ?  (daily 04:30). 03:00 GroupRollupNightly and 06:00
 * OpportunityOverdue are house-reserved; 04:00 is the SCRUM-550 proposal.
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-
 * Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt werden:
 *
 *   System.schedule('SCRUM-553 DemoReservationWatch', '0 30 4 * * ?',
 *                   new DemoReservationScheduler());
 *
 * Test-Org: Org-Step durch developer-agent. Prod-Org: Org-Step bei Release
 * durch @devops-agent. OHNE diesen Schritt läuft der Code deployed, aber NIE
 * (Haus 550).
 *
 * @author developer-agent
 * @date 2026-12-23
 */
global class DemoReservationScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id noShowId = Database.executeBatch(new DemoReservationNoShowBatch(),
                                            DemoReservationNoShowBatch.DEFAULT_BATCH_SIZE);
        System.debug('SCRUM-553 DemoReservationScheduler: NoShow-Batch gestartet, Id=' + noShowId);
        Id overdueId = Database.executeBatch(new DemoReservationOverdueBatch(),
                                             DemoReservationOverdueBatch.DEFAULT_BATCH_SIZE);
        System.debug('SCRUM-553 DemoReservationScheduler: Overdue-Batch gestartet, Id=' + overdueId);
    }
}
