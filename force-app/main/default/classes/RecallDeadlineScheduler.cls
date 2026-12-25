/**
 * SCRUM-564 Product Recall: Schedulable fuer den taeglichen
 * Deadline-Batch (AC7). Startet nur den Batch, keine eigene Logik
 * (house Shape CaseReminderScheduler, SCRUM-436).
 *
 * CRON: 0 0 7 * * ?  (taeglich, 7 Uhr) — 07:00 ist frei (gemessen:
 * belegt sind 01:00-06:00 + Sonderlagen).
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der
 * CRON-Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt
 * werden:
 *
 *   System.schedule('SCRUM-564 RecallDeadline', '0 0 7 * * ?',
 *                   new RecallDeadlineScheduler());
 *
 * OHNE diesen Org-Schritt ist der Code deployed, laeuft aber NIE.
 * Test-Org: Developer beim Implementierungs-Deploy (dieses Ticket).
 * Prod-Org: @devops-agent beim Release.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
global class RecallDeadlineScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new RecallDeadlineBatch(),
                RecallDeadlineBatch.DEFAULT_BATCH_SIZE);
        System.debug('RecallDeadlineScheduler: Batch gestartet, Id=' + batchId);
    }
}
