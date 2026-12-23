/**
 * SCRUM-553 AC8: early warning for the collision "loan overdue + next
 * reservation about to start".
 *
 * Scope: open loans (Loan_Is_Open__c = TRUE) whose due date is past
 * (Loan_Due_Datum__c < TODAY) AND whose device carries a Reserved
 * reservation starting within [TODAY, TODAY + warningWindowDays] — the
 * day-granular reading of "startet in unter 48 h" at the 04:30 nightly run
 * (48 h = PO proposal, window adjustable via warningWindowDays).
 *
 * Notified: the colleague who still has the device (Loan_Colleague__c) AND
 * the colleague waiting with the reservation (Reservation_Colleague__c), so
 * both can find a solution early (FeedItem + email, DemoReservationNotifier).
 *
 * Org-Step: runs only through DemoReservationScheduler (System.schedule,
 * daily 04:30) — house 550: without the schedule step the code never runs.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
global class DemoReservationOverdueBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** Warning window in days before a reservation start (48 h = PO proposal). */
    @TestVisible public static Integer warningWindowDays = 2;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // Stage 1: the overdue open loans. The reservations on their devices
        // are stage 2 inside execute() — SOQL cannot reach a sibling
        // relationship through a parent lookup (measured: neither the flat
        // 'Demo_Reservations__r' nor a nested 'Loan_Records_History__r.…'
        // compiles from Loan_Record__c).
        return Database.getQueryLocator(
            'SELECT Id, Name, Loan_Devic__c, Loan_Colleague__c, Loan_Due_Datum__c ' +
            'FROM Loan_Record__c ' +
            'WHERE Loan_Is_Open__c = TRUE ' +
            'AND Loan_Due_Datum__c < TODAY');
    }

    public void execute(Database.BatchableContext bc, List<Loan_Record__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        Set<Id> deviceIds = new Set<Id>();
        for (Loan_Record__c loan : scope) {
            if (loan.Loan_Devic__c != null) {
                deviceIds.add(loan.Loan_Devic__c);
            }
        }
        if (deviceIds.isEmpty()) {
            return;
        }
        // Stage 2: one query per chunk — the Reserved reservations on these
        // devices that start within [TODAY, TODAY + warningWindowDays]
        // (the day-granular reading of "unter 48 h" at the 04:30 run).
        Date windowEnd = Date.today() + warningWindowDays;
        Map<Id, List<Demo_Reservation__c>> resByDevice = new Map<Id, List<Demo_Reservation__c>>();
        for (Demo_Reservation__c res : [
                SELECT Id, Name, Reservation_Device__c, Reservation_Colleague__c,
                       Reservation_Start_Date__c, Reservation_End_Date__c
                FROM Demo_Reservation__c
                WHERE Reservation_Device__c IN :deviceIds
                  AND Reservation_Status__c = 'Reserved'
                  AND Reservation_Start_Date__c >= TODAY
                  AND Reservation_Start_Date__c <= :windowEnd]) {
            if (!resByDevice.containsKey(res.Reservation_Device__c)) {
                resByDevice.put(res.Reservation_Device__c, new List<Demo_Reservation__c>());
            }
            resByDevice.get(res.Reservation_Device__c).add(res);
        }
        List<DemoReservationNotifier.Notice> notices = new List<DemoReservationNotifier.Notice>();
        for (Loan_Record__c loan : scope) {
            List<Demo_Reservation__c> reservations = resByDevice.get(loan.Loan_Devic__c);
            if (reservations == null) {
                continue;
            }
            for (Demo_Reservation__c res : reservations) {
                String loanSide = 'Das Gerät dieser überfälligen Leihe ' + loan.Name
                    + ' (fällig seit ' + fmt(loan.Loan_Due_Datum__c) + ') war für die Reservierung '
                    + res.Name + ' vom ' + fmt(res.Reservation_Start_Date__c) + ' bis '
                    + fmt(res.Reservation_End_Date__c) + ' vorgemermt.';
                if (loan.Loan_Colleague__c != null) {
                    notices.add(new DemoReservationNotifier.Notice(
                        loan.Loan_Colleague__c,
                        'Leihe überfällig, Reservierung steht vor der Tür: ' + loan.Name,
                        loanSide + ' Bitte so früh wie möglich zurückbringen oder die Reservierung '
                        + 'mit dem reservierenden Kollegen abstimmen.'));
                }
                if (res.Reservation_Colleague__c != null) {
                    notices.add(new DemoReservationNotifier.Notice(
                        res.Reservation_Colleague__c,
                        'Reservierung ' + res.Name + ' gefährdet: Leihe überfällig',
                        'Das Gerät Ihrer Reservierung ' + res.Name + ' ('
                        + fmt(res.Reservation_Start_Date__c) + ' - ' + fmt(res.Reservation_End_Date__c)
                        + ') ist noch verliehen und die Leihe ist überfällig (fällig seit '
                        + fmt(loan.Loan_Due_Datum__c) + '). Bitte frühzeitig mit dem ausleihenden '
                        + 'Kollegen eine Lösung finden.'));
                }
            }
        }
        DemoReservationNotifier.send(notices);
    }

    public void finish(Database.BatchableContext bc) {
        // Notifications go out per chunk inside execute(); nothing is
        // aggregated at the end (Batchable requires the method).
    }

    private static String fmt(Date d) {
        if (d == null) {
            return '-';
        }
        String iso = String.valueOf(d);
        return iso.substring(8, 10) + '.' + iso.substring(5, 7) + '.' + iso.substring(0, 4);
    }
}
