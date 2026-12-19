/**
 * ContactErasureScheduler — Schedulable für den nächtlichen DSGVO-Löschlauf
 * (SCRUM-544, Build-Spec docs/SCRUM-544-design.md §3 + Org-Schritt S1).
 * Startet nur den Batch ContactErasureBatch, keine eigene Logik.
 *
 * CRON-Vorschlag: 0 0 1 * * ?  (täglich 1 Uhr nachts). Der Design-Befund
 * (CronTrigger-Abfrage, docs/SCRUM-544-notizen.md) zeigt 2,3,4,5,6 Uhr
 * belegt — 1 Uhr ist frei. Endgültige Slot-Entscheidung: @devops-agent.
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-
 * Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt werden:
 *
 *   System.schedule('SCRUM-544 ContactErasure', '0 0 1 * * ?',
 *                   new ContactErasureScheduler());
 *
 * OHNE diesen Org-Schritt (S1, @devops-agent) ist der Code deployed, läuft
 * aber NIE. Read-back: SELECT CronExpression FROM CronTrigger.
 *
 * @author developer-agent
 * @date 2026-12-19
 */
global class ContactErasureScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new ContactErasureBatch(),
                                           ContactErasureBatch.DEFAULT_BATCH_SIZE);
        System.debug('ContactErasureScheduler: Batch gestartet, Id=' + batchId);
    }
}