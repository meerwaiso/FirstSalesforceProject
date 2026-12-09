/**
 * [SCRUM-520] Schedulable für den nächtlichen Renewal-Lauf.
 * Startet nur den Rebuilder, keine eigene Logik (Haus-Pattern SCRUM-417/504).
 *
 * CRON-Vorschlag: 0 30 3 * * ?  (täglich, 3:30 Uhr nachts).
 * 3:00 ist durch SCRUM-417/504 belegt (Befund B7) — DevOps prüft die Kollision
 * in der Org, bevor System.schedule gesetzt wird.
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-
 * Eintrag wird NICHT per Deploy angelegt und muss in der Org gesetzt werden:
 *
 *   System.schedule('SCRUM-520 Renewal', '0 30 3 * * ?',
 *                   new SCRUM520RenewalScheduler());
 *
 * OHNE diesen Org-Schritt ist der Code deployed, läuft aber NIE.
 * → @devops-agent (Org-Schritt, siehe Design-Doc „Offene Punkte").
 *
 * @author developer-agent
 * @date 2026-12-09
 */
global class SCRUM520RenewalScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        SCRUM520RenewalRebuilder.run();
        System.debug('SCRUM520RenewalScheduler: Renewal-Vollrecompute abgeschlossen');
    }
}