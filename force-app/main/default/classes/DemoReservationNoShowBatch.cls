/**
 * SCRUM-553 AC7: no-show release. A Reserved reservation whose start is two
 * full days in the past (Start <= TODAY - 2, house interpretation of "zwei
 * Tage nach Reservierungsbeginn") is released automatically and the reserving
 * colleague is notified (FeedItem + email, DemoReservationNotifier).
 *
 * The Released transition passes the AC4 gate only through
 * DemoReservationGuard.batchContext (house Engine-Space pattern).
 *
 * Org-Step: this batch never runs on its own — DemoReservationScheduler is
 * scheduled daily at 04:30 via System.schedule in Test-Org (developer) and
 * Prod (devops at release). Without that step the code is deployed but never
 * runs (house 550).
 *
 * @author developer-agent
 * @date 2026-12-23
 */
global class DemoReservationNoShowBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** No-show threshold in days after the reservation start (PO-adjustable). */
    @TestVisible public static Integer noShowDays = 2;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // Measured (probe 2026-12-23, Test-Org): dynamic SOQL refuses
        // arithmetic on TODAY ("unexpected token: '-'"), refuses quoted date
        // strings ("must be of type date and should not be enclosed in
        // quotes"), and Apex 'str' + Date concatenation appends " 00:00:00"
        // ("unexpected token: '00'"). What works: String.valueOf(Date)
        // inlined as a bare yyyy-MM-dd literal.
        Date cutoff = Date.today() - noShowDays;
        return Database.getQueryLocator(
            'SELECT Id, Name, Reservation_Device__c, Reservation_Colleague__c, ' +
            'Reservation_Start_Date__c, Reservation_End_Date__c ' +
            'FROM Demo_Reservation__c ' +
            'WHERE Reservation_Status__c = \'Reserved\' ' +
            'AND Reservation_Start_Date__c <= ' + String.valueOf(cutoff));
    }

    public void execute(Database.BatchableContext bc, List<Demo_Reservation__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        List<Demo_Reservation__c> toRelease = new List<Demo_Reservation__c>();
        for (Demo_Reservation__c r : scope) {
            toRelease.add(new Demo_Reservation__c(Id = r.Id, Reservation_Status__c = 'Released'));
        }
        DemoReservationGuard.batchContext = true;
        try {
            update toRelease;
        } finally {
            DemoReservationGuard.batchContext = false;
        }
        List<DemoReservationNotifier.Notice> notices = new List<DemoReservationNotifier.Notice>();
        for (Demo_Reservation__c r : scope) {
            if (r.Reservation_Colleague__c == null) {
                continue;
            }
            notices.add(new DemoReservationNotifier.Notice(
                r.Reservation_Colleague__c,
                'Reservierung freigegeben: ' + r.Name,
                'Die Reservierung ' + r.Name + ' wurde automatisch freigegeben: Das Gerät war '
                + 'zwei Tage nach Reservierungsbeginn (' + fmt(r.Reservation_Start_Date__c)
                + ') nicht abgeholt worden.'));
        }
        DemoReservationNotifier.send(notices);
    }

    public void finish(Database.BatchableContext bc) {
        // Notifications go out per chunk inside execute(); nothing is
        // aggregated at the end (Batchable requires the method — house
        // GroupRollupNightlyBatch.finish groups drift pairs, this has none).
    }

    private static String fmt(Date d) {
        if (d == null) {
            return '-';
        }
        String iso = String.valueOf(d);
        return iso.substring(8, 10) + '.' + iso.substring(5, 7) + '.' + iso.substring(0, 4);
    }
}
