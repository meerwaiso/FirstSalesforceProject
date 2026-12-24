/**
 * [SCRUM-555] Scheduler fuer ReferenzErneuerungBatch.
 * CRON-Vorschlag: 0 20 4 * * ? (04:20 taeglich) — frei (O-3-Pruefung s.o.).
 * CRON ist Laufzeit, kein Deploy-Artefakt (s. ReferenzEscalationScheduler).
 */
global with sharing class ReferenzErneuerungScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Database.executeBatch(new ReferenzErneuerungBatch(), 50);
    }
}