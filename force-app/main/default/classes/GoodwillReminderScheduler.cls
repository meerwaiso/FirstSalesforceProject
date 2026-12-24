/**
 * [SCRUM-561] Schedulable fuer den taeglichen Ueberfaelligkeits-Batch der
 * Gutmachungs-Gesten (AC7).
 *
 * Startet nur den Batch, keine eigene Logik (house Shape
 * CaseReminderScheduler, SCRUM-436).
 *
 * CRON: 0 0 5 * * ?  (taeglich, 05:00).
 * Reserviert laut Haus: 01:00 (436), 02:00 (388), 03:00 (417/504),
 * 04:00 (442), 06:00 (390) -> 05:00 ist frei (Architect-Befund).
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der
 * CRON-Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt
 * werden:
 *
 *   System.schedule('SCRUM-561 GoodwillReminder', '0 0 5 * * ?',
 *                   new GoodwillReminderScheduler());
 *
 * OHNE diesen Org-Schritt ist der Code deployed, laeuft aber NIE.
 * -> Test-Org: Developer beim Deploy; Prod-Org: DevOps beim Release.
 *
 * @author developer-agent
 * @date 2026-12-24
 */
global class GoodwillReminderScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new GoodwillReminderBatch(),
                GoodwillReminderBatch.DEFAULT_BATCH_SIZE);
        System.debug('GoodwillReminderScheduler: Batch gestartet, Id=' +
                batchId);
    }
}