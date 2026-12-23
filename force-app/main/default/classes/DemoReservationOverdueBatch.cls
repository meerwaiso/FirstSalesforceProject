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
        return Database.getQueryLocator(
            'SELECT Id, Name, Loan_Devic__c, Loan_Colleague__c, Loan_Due_Datum__c, ' +
            '(SELECT Id, Name, Reservation_Colleague__c, Reservation_Start_Date__c, Reservation_End_Date__c ' +
            ' FROM Demo_Reservations__r ' +
            ' WHERE Reservation_Status__c = \'Reserved\' ' +
            ' AND Reservation_Start_Date__c >= TODAY ' +
            ' AND Reservation_Start_Date__c <= TODAY + ' + warningWindowDays + ') ' +
            'FROM Loan_Record__c ' +
            'WHERE Loan_Is_Open__c = TRUE ' +
            'AND Loan_Due_Datum__c < TODAY');
    }

    public void execute(Database.BatchableContext bc, List<Loan_Record__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        List<DemoReservationNotifier.Notice> notices = new List<DemoReservationNotifier.Notice>();
        for (Loan_Record__c loan : scope) {
            if (loan.Demo_Reservations__r == null || loan.Demo_Reservations__r.isEmpty()) {
                continue;
            }
            for (Demo_Reservation__c res : loan.Demo_Reservations__r) {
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

    private static String fmt(Date d) {
        if (d == null) {
            return '-';
        }
        String iso = String.valueOf(d);
        return iso.substring(8, 10) + '.' + iso.substring(5, 7) + '.' + iso.substring(0, 4);
    }
}
