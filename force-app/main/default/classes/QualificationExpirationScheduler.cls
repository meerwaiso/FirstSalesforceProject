/**
 * [SCRUM-580] Scheduler fuer den nightly Verfallserinnerungs-Batch.
 * CRON-Vorschlag '0 15 5 * * ?' (Haus-Slots gemessen: 03:00/04:00/
 * 04:30/06:00 reserviert, 05:00 = 577 Viability, 05:30 = 578
 * Reconcile - 05:15 frei). System.schedule ist Release-Org-Step
 * (Haus 550/553/577/578-Präzedenz) - ohne ihn laeuft nichts.
 */
global class QualificationExpirationScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Database.executeBatch(new QualificationExpirationBatch(),
                              QualificationExpirationBatch.DEFAULT_BATCH_SIZE);
    }
}
