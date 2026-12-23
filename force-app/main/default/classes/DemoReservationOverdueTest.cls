/**
 * [SCRUM-553] DemoReservationOverdueTest — AC8 (early warning when a loan is
 * overdue and the next reservation on the same device is about to start).
 *
 * T10  open loan past its due date + a Reserved reservation on the same
 *      device starting within [TODAY, TODAY + 2] (the day-granular reading of
 *      "unter 48 h" at the 04:30 run) -> BOTH colleagues are notified: the
 *      one who still has the device (Loan_Colleague__c) and the one waiting
 *      (Reservation_Colleague__c).
 * Boundary: a reservation starting TODAY + 3 is outside the window and stays
 *      silent. Nothing changes state: the loan stays open, the reservation
 *      stays Reserved.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
@isTest
private class DemoReservationOverdueTest {

    private static final Date TODAY = Date.today();

    private static Id devId;
    private static Id custId;
    private static Id holderId; // the colleague who still has the device
    private static Id waiterId; // the colleague waiting with the reservation

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('o553' + tag).length() > 8 ? ('o553' + tag).substring(0, 8) : ('o553' + tag);
        User u = new User(
            ProfileId = p.Id, LastName = 'Overdue553' + tag, Alias = alias,
            Email = 's553o' + tag + '_' + stamp + '@example.invalid',
            Username = 's553o' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true // Objekt-Edit nicht capped (537)
        );
        insert u; // Setup-DML (MIXED_DML: VOR allem fachlichen)
        return u;
    }

    @TestSetup
    static void setup_fixtures() {
        insert new Account(Name = '553 Overdue Customer');
        insert new Demo_Devic__c(Designation_Name__c = '553 Overdue Scanner', Serial_Number__c = 'SN-553-O01');
        devId = [SELECT Id FROM Demo_Devic__c WHERE Serial_Number__c = 'SN-553-O01'].Id;
        custId = [SELECT Id FROM Account WHERE Name = '553 Overdue Customer'].Id;
        holderId = mkUser('hold').Id;
        waiterId = mkUser('wait').Id;
    }

    private static void seedOverdueLoanAndReservation(Date resStart) {
        insert new Loan_Record__c(
            Loan_Devic__c = devId, Loan_Customer__c = custId, Loan_Colleague__c = holderId,
            Loan_Start_Datum__c = TODAY - 10, Loan_Due_Datum__c = TODAY - 1); // open, overdue
        insert new Demo_Reservation__c(
            Reservation_Device__c = devId, Reservation_Customer__c = custId,
            Reservation_Colleague__c = waiterId,
            Reservation_Start_Date__c = resStart, Reservation_End_Date__c = resStart + 4);
    }

    private static void runBatch() {
        DemoReservationNotifier.sentInTest.clear();
        Test.startTest();
        Database.executeBatch(new DemoReservationOverdueBatch(), DemoReservationOverdueBatch.DEFAULT_BATCH_SIZE);
        Test.stopTest();
    }

    private static Boolean told(Id userId, String keyword) {
        for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
            if (n.userId == userId && n.body.contains(keyword)) {
                return true;
            }
        }
        return false;
    }

    @isTest
    static void ac8_overdueLoanNextReservationSoon_tellsBoth() {
        seedOverdueLoanAndReservation(TODAY + 1); // inside [TODAY, TODAY + 2]

        runBatch();

        System.assert(told(holderId, 'überfällig'),
            'AC8/T10: the colleague who still has the device was told');
        System.assert(told(waiterId, 'Reservierung'),
            'AC8/T10: the waiting colleague was told');
        // Nothing changes state.
        System.assertEquals(null,
            [SELECT Loan_Return_Datum__c FROM Loan_Record__c].Loan_Return_Datum__c,
            'AC8: the loan stays open — the warning changes nothing');
        System.assertEquals('Reserved',
            [SELECT Reservation_Status__c FROM Demo_Reservation__c].Reservation_Status__c,
            'AC8: the reservation stays Reserved');
    }

    @isTest
    static void ac8_boundary_startInTwoDays_stillWarns() {
        seedOverdueLoanAndReservation(TODAY + 2); // window edge: still inside
        runBatch();
        System.assert(told(waiterId, 'Reservierung'),
            'AC8 boundary: Start = TODAY + 2 is inside the 48-h reading');
    }

    @isTest
    static void ac8_boundary_startInThreeDays_staysSilent() {
        seedOverdueLoanAndReservation(TODAY + 3); // one day past the window
        runBatch();
        System.assertEquals(false, told(waiterId, 'Reservierung'),
            'AC8 boundary: Start = TODAY + 3 is outside [TODAY, TODAY + 2] — no warning');
        System.assertEquals(false, told(holderId, 'überfällig'),
            'AC8 boundary: without an upcoming reservation the holder is not warned either');
    }

    @isTest
    static void ac8_overdueLoanWithoutNextReservation_staysSilent() {
        // Only the overdue loan, no reservation on the device.
        insert new Loan_Record__c(
            Loan_Devic__c = devId, Loan_Customer__c = custId, Loan_Colleague__c = holderId,
            Loan_Start_Datum__c = TODAY - 10, Loan_Due_Datum__c = TODAY - 1);

        runBatch();

        System.assertEquals(0, DemoReservationNotifier.sentInTest.size(),
            'AC8: without an upcoming reservation nobody is warned');
    }
}
