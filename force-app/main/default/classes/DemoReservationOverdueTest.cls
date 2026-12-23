/**
 * [SCRUM-553] DemoReservationOverdueTest — AC8 (early warning).
 *
 * T10 an open loan whose due date is in the past AND whose device carries a
 * Reserved reservation starting within the warning window (start in
 * [TODAY, TODAY + 2] — the day-granular reading of "unter 48 h" at the
 * 04:30 run) produces a warning for the loaning colleague (holder) AND the
 * reserving colleague (waiter), via DemoReservationNotifier.sentInTest.
 * Boundary: start in TODAY + 3 stays silent. Closed loans stay silent.
 *
 * Fixture Ids are re-queried per method and the users are created INSIDE
 * the method: statics set in @TestSetup do not reach the test method
 * (skill running-apex-tests, measured in DemoReservationNoShowTest), and
 * the users must exist before the business DML anyway (MIXED_DML).
 *
 * @author developer-agent
 * @date 2026-12-23
 */
@isTest
private class DemoReservationOverdueTest {

    private static final Date TODAY = Date.today();

    private static Id devId() {
        return [SELECT Id FROM Demo_Devic__c WHERE Serial_Number__c = 'SN-553-O01'].Id;
    }

    private static Id custId() {
        return [SELECT Id FROM Account WHERE Name = '553 Overdue Customer'].Id;
    }

    private static User mkUser(String tag) {
        Long stamp = DateTime.now().getTime() / 1000;
        return new User(
            Username = 's553o' + tag + '_' + stamp + '@example.invalid',
            LastName = 'Overdue' + tag,
            Email = 's553o' + tag + '_' + stamp + '@example.invalid',
            Alias = 'o' + tag,
            TimeZoneSidKey = 'Europe/Berlin',
            LocaleSidKey = 'en_US',
            LanguageLocaleKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User'].Id
        );
    }

    @TestSetup
    static void setup_fixtures() {
        insert new Account(Name = '553 Overdue Customer');
        insert new Demo_Devic__c(Designation_Name__c = '553 Overdue Scanner', Serial_Number__c = 'SN-553-O01');
    }

    private static void runBatch() {
        DemoReservationNotifier.sentInTest.clear();
        Test.startTest();
        Database.executeBatch(new DemoReservationOverdueBatch(), DemoReservationOverdueBatch.DEFAULT_BATCH_SIZE);
        Test.stopTest();
    }

    @isTest
    static void ac8_overdueLoan_withUpcomingReservation_warnsBoth() {
        // Setup-DML (MIXED_DML: VOR allem fachlichen, Haus SCRUM550NotifyTest).
        User holder = mkUser('h1');
        User waiter = mkUser('w1');
        insert new List<User>{ holder, waiter };

        Loan_Record__c loan = new Loan_Record__c(
            Loan_Devic__c = devId(),
            Loan_Colleague__c = holder.Id,
            Loan_Start_Datum__c = TODAY - 14,
            Loan_Due_Datum__c = TODAY - 3); // überfällig
        insert loan;
        Demo_Reservation__c res = new Demo_Reservation__c(
            Reservation_Device__c = devId(),
            Reservation_Customer__c = custId(),
            Reservation_Start_Date__c = TODAY + 1, // im Warn-Fenster [TODAY, TODAY+2]
            Reservation_End_Date__c = TODAY + 6,
            Reservation_Colleague__c = waiter.Id);
        insert res;

        runBatch();

        Boolean holderTold = false;
        Boolean waiterTold = false;
        for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
            if (n.userId == holder.Id && n.subject.contains('überfällig')) {
                holderTold = true;
            }
            if (n.userId == waiter.Id && n.subject.contains('gefährdet')) {
                waiterTold = true;
            }
        }
        System.assert(holderTold, 'AC8/T10: the colleague holding the overdue device was warned');
        System.assert(waiterTold, 'AC8/T10: the colleague waiting for the device was warned early enough');
    }

    @isTest
    static void ac8_boundary_startInTwoDays_stillWarns() {
        User holder = mkUser('h2');
        User waiter = mkUser('w2');
        insert new List<User>{ holder, waiter };

        Loan_Record__c loan = new Loan_Record__c(
            Loan_Devic__c = devId(),
            Loan_Colleague__c = holder.Id,
            Loan_Start_Datum__c = TODAY - 10,
            Loan_Due_Datum__c = TODAY - 1);
        insert loan;
        Demo_Reservation__c res = new Demo_Reservation__c(
            Reservation_Device__c = devId(),
            Reservation_Customer__c = custId(),
            Reservation_Start_Date__c = TODAY + 2, // Endpoint des Fensters
            Reservation_End_Date__c = TODAY + 8,
            Reservation_Colleague__c = waiter.Id);
        insert res;

        runBatch();

        Boolean waiterTold = false;
        for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
            if (n.userId == waiter.Id) {
                waiterTold = true;
            }
        }
        System.assert(waiterTold, 'AC8 boundary: Start = TODAY + 2 is still inside the window -> warn');
    }

    @isTest
    static void ac8_boundary_startInThreeDays_staysSilent() {
        User holder = mkUser('h3');
        User waiter = mkUser('w3');
        insert new List<User>{ holder, waiter };

        Loan_Record__c loan = new Loan_Record__c(
            Loan_Devic__c = devId(),
            Loan_Colleague__c = holder.Id,
            Loan_Start_Datum__c = TODAY - 10,
            Loan_Due_Datum__c = TODAY - 1);
        insert loan;
        Demo_Reservation__c res = new Demo_Reservation__c(
            Reservation_Device__c = devId(),
            Reservation_Customer__c = custId(),
            Reservation_Start_Date__c = TODAY + 3, // eine outside das Fenster
            Reservation_End_Date__c = TODAY + 9,
            Reservation_Colleague__c = waiter.Id);
        insert res;

        runBatch();

        System.assertEquals(0, DemoReservationNotifier.sentInTest.size(),
            'AC8 boundary: Start = TODAY + 3 is outside the window -> silence');
    }

    @isTest
    static void ac8_closedLoan_staysSilent() {
        Loan_Record__c loan = new Loan_Record__c(
            Loan_Devic__c = devId(),
            Loan_Start_Datum__c = TODAY - 20,
            Loan_Return_Datum__c = TODAY - 2); // Rückgabe gesetzt -> Loan_Is_Open__c = false
        insert loan;
        // Closed loans carry no due date in the house model; the batch must
        // not touch them even if a reservation sits on the device.
        Demo_Reservation__c res = new Demo_Reservation__c(
            Reservation_Device__c = devId(),
            Reservation_Customer__c = custId(),
            Reservation_Start_Date__c = TODAY,
            Reservation_End_Date__c = TODAY + 5);
        insert res;

        runBatch();

        System.assertEquals(0, DemoReservationNotifier.sentInTest.size(),
            'AC12: closed loans never trigger the warning');
    }
}
