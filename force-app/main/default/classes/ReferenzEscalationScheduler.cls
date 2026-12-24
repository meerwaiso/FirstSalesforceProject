/**
 * [SCRUM-555] Scheduler fuer ReferenzEscalationBatch.
 * CRON-Vorschlag: 0 10 4 * * ? (04:10 taeglich). O-3-Kollisionspruefung
 * 2026-12-23: 04:00 ist durch AccountSatisfactionScheduler/
 * KontingentNotifyScheduler/OpportunityRiskScheduler bereits vorgeschlagen,
 * 04:30 durch DemoReservationScheduler — 04:10 ist frei.
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-
 * Eintrag wird NICHT per Deploy angelegt und muss in der Org per
 * System.schedule gesetzt werden (Developer in Test-Org, DevOps in Prod).
 */
global with sharing class ReferenzEscalationScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Database.executeBatch(new ReferenzEscalationBatch(), 50);
    }
}