/**
 * [SCRUM-562] Scheduler fuer beide Warnbatches (Haus 555
 * ReferenzEscalationScheduler: CRON-Vorschlag im Kommentar, Scheduled
 * Jobs sind LAUFZEIT-Objekte — KEINE Metadata; der CRON-Eintrag wird in
 * der Org per System.schedule gesetzt: Developer in Test-Org, DevOps in
 * Prod, Org-Step 1/7 des Designs).
 *
 * CRON-Vorschlag: 0 30 4 * * ? (04:30 taeglich) — 04:30 ist laut
 * ReferenzEscalationScheduler-Kommentar bereits durch
 * DemoReservationScheduler belegt; Kollisionspruefung beim Setzen in der
 * Org (AsyncApexJob-Readback, Org-Step 1).
 */
global with sharing class RahmenvertragWarnScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Database.executeBatch(new RahmenvertragRiskBatch(), 50);
        Database.executeBatch(new RahmenvertragErneuerungBatch(), 50);
    }
}
