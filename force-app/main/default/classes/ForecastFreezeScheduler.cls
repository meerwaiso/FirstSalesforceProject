/**
 * [SCRUM-527] ForecastFreezeScheduler — nightly Freeze-Check (house-Scheduler-
 * Muster SCRUM-520/453: die Klasse ist LAUFZEIT-Code, der CRON-Eintrag ist ein
 * Org-Schritt via System.schedule — nicht per Deploy anlegbar).
 *
 * Logik: das letzte Quartalsende, das FRUEHENSPTENS 3 Tage her ist und noch
 * keine Snapshots hat, wird mit dem Freeze-Batch eingefroren.
 *
 * GRACE-FENSTER (Abweichung vom Design-Wortlaut, im Handoff gemeldet): das
 * Design sagt "letztes Quartalsende vor heute". Wuerde das buchstaeblich
 * genommen, friert der Lauf am 11.12. das noch offene 2026-Q3 mit DEZEMBER-
 * Zahlen ein — genau das, was die bekannten Einschraenkungen des Designs
 * verbieten ("die Zahlen dieses Tages sind nicht rekonstruierbar"). Mit 3-Tage-
 * Fenster gilt: am Quartalsende (oder die Tage danach, wenn der Job ausgefallen
 * war — "die naechste Nacht heilt erneut") wird eingefroren; Quartale, deren
 * Ende laenger her ist, bleiben unangetastet (kein falsch-datierter Snapshot).
 *
 * CRON-Vorschlag: 0 15 3 * * ?  (3:15 — 3:00 ist durch SCRUM-417/504/520
 * belegt, 3:30 durch SCRUM-520; DevOps prft die Kollision in der Org).
 *
 *   System.schedule('SCRUM-527 Forecast Freeze', '0 15 3 * * ?',
 *                   new ForecastFreezeScheduler());
 *
 * @author developer-agent
 * @date 2026-12-11
 */
global class ForecastFreezeScheduler implements Schedulable {

    /** Tage Gnadenfrist nach dem Quartalsende fuer einen Nach-freeze. */
    public static final Integer FREEZE_GRACE_DAYS = 3;

    global void execute(SchedulableContext ctx) {
        freezeIfDue(Date.today());
    }

    /**
     * Kernlogik, extrahiert fuer Testbarkeit: das Datum wird injiziert, damit
     * Tests alle Aeste (Quartalsende-Tag, Q1-Ueberlauf, Gnadenfenster,
     * Freeze-Pfad) deterministisch treiben koennen. execute() ruft die Methode
     * mit Date.today() auf — Laufzeit-Verhalten bleibt identisch.
     *
     * @param today Referenzdatum fuer die Freeze-Entscheidung.
     */
    @TestVisible
    private static void freezeIfDue(Date today) {
        Integer qn = ForecastGuard.quarterNumber(today);
        Date thisQuarterEnd = ForecastGuard.quarterEnd(today.year(), qn);

        Date targetEnd;
        if (today >= thisQuarterEnd) {
            targetEnd = thisQuarterEnd; // heute ist der letzte Tag des Quartals
        } else {
            Integer py = today.year();
            Integer pq = qn - 1;
            if (pq == 0) {
                pq = 4;
                py--;
            }
            targetEnd = ForecastGuard.quarterEnd(py, pq);
        }

        // Gnadenfenster: nicht "falsch datieren" statt nicht freeze'n.
        if (today > targetEnd.addDays(FREEZE_GRACE_DAYS)) {
            System.debug(LoggingLevel.INFO,
                    'SCRUM-527 FreezeScheduler: ' + targetEnd
                    + ' liegt laenger als ' + FREEZE_GRACE_DAYS
                    + ' Tage zurueck — kein Freeze (kein rekonstruierbarer Stichtag).');
            return;
        }

        String quarterKey = ForecastGuard.quarterKey(targetEnd);
        Integer existing = [
            SELECT COUNT() FROM Forecast_Snapshot__c
            WHERE Quarter_Key__c = :quarterKey
        ];
        if (existing > 0) {
            return; // schon eingefroren — nichts zu tun
        }
        String batchId = ForecastFreezeBatch.freeze(quarterKey);
        System.debug(LoggingLevel.INFO,
                'SCRUM-527 FreezeScheduler: starte Freeze ' + quarterKey
                + ' (Batch ' + batchId + ')');
    }
}