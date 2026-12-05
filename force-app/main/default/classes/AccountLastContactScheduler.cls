/**
 * AccountLastContactScheduler — Schedulable für den nächtlichen SCRUM-504-Lauf.
 * Startet nur den Rebuilder, keine eigene Logik (Template 388).
 *
 * CRON: 0 0 3 * * ?  (täglich, 3 Uhr nachts).
 * Zeitfenster belegt: 2 Uhr = SCRUM-388 (AccountReactivationScheduler),
 * 6 Uhr = OpportunityOverdueScheduler → 3 Uhr frei (Design #5).
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-
 * Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt werden:
 *
 *   System.schedule('SCRUM-504 LastContact nightly', '0 0 3 * * ?',
 *                   new AccountLastContactScheduler());
 *
 * OHNE diesen Org-Schritt ist der Code deployed, läuft aber NIE.
 * → Org-Schritt Test-Org: Developer (Design „Org-Schritte" #3, CronTrigger-
 *   Readback in den Handoff); Prod: DevOps im Release-Schritt (ADR-6).
 *
 * @author developer-agent
 * @date 2026-12-04
 */
global class AccountLastContactScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new AccountLastContactRebuilder(),
                                           AccountLastContactRebuilder.DEFAULT_BATCH_SIZE);
        System.debug('AccountLastContactScheduler: Batch gestartet, Id=' + batchId);
    }
}
