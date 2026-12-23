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
 * FLS-Gate C (review PR #300): fixture DML runs under System.runAs with a
 * user holding SCRUM553_Reservation + SCRUM468_Loan (the loan insert needs
 * create/edit on Loan_Record__c, the guard's overlap query reads the device
 * and loan fields) — house 442/537, the pattern of GuardTest/FlsTest in
 * this same PR. Setup DML (all users + PSAs) first, the whole fachliche DML
 * INSIDE the runAs savepoint: measured this session, business DML outside
 * runAs after a PSA insert throws MIXED_DML_OPERATION even in setup-first
 * order (Run 707WU00001cPyzu).
 *
 * Fixture Ids are re-queried per method and the users are created INSIDE
 * the method: statics set in @TestSetup do not reach the test method
 * (skill running-apex-tests, measured in DemoReservationNoShowTest).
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
        User actor = mkUser('a1');
        insert new List<User>{ holder, waiter, actor };
        insert new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId = actor.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM553_Reservation'].Id),
            new PermissionSetAssignment(AssigneeId = actor.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM468_Loan'].Id)
        };

        Id dev = devId();
        Id cust = custId();
        Boolean holderTold = false;
        Boolean waiterTold = false;
        String waiterBody = '';
        System.runAs(actor) {
            Loan_Record__c loan = new Loan_Record__c(
                Loan_Devic__c = dev,
                Loan_Colleague__c = holder.Id,
                Loan_Start_Datum__c = TODAY - 14,
                Loan_Due_Datum__c = TODAY - 3); // überfällig
            insert loan;
            Demo_Reservation__c res = new Demo_Reservation__c(
                Reservation_Device__c = dev,
                Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY + 1, // im Warn-Fenster [TODAY, TODAY+2]
                Reservation_End_Date__c = TODAY + 6,
                Reservation_Colleague__c = waiter.Id);
            insert res;

            runBatch();

            for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
                if (n.userId == holder.Id && n.subject.contains('überfällig')) {
                    holderTold = true;
                }
                if (n.userId == waiter.Id && n.subject.contains('gefährdet')) {
                    waiterTold = true;
                    waiterBody = n.body;
                }
            }
        }
        // Review PR #300 (nicht blockierend): content, not just delivery.
        System.assert(holderTold, 'AC8/T10: the colleague holding the overdue device was warned');
        System.assert(waiterTold, 'AC8/T10: the colleague waiting for the device was warned early enough');
        System.assert(waiterBody.contains('Reservierung') || waiterBody.contains('RES-'),
            'AC8/T10: the waiter notice names the reservation — body: ' + waiterBody);
    }

    @isTest
    static void ac8_boundary_startInTwoDays_stillWarns() {
        User holder = mkUser('h2');
        User waiter = mkUser('w2');
        User actor = mkUser('a2');
        insert new List<User>{ holder, waiter, actor };
        insert new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId = actor.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM553_Reservation'].Id),
            new PermissionSetAssignment(AssigneeId = actor.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM468_Loan'].Id)
        };

        Id dev = devId();
        Id cust = custId();
        Boolean waiterTold = false;
        System.runAs(actor) {
            Loan_Record__c loan = new Loan_Record__c(
                Loan_Devic__c = dev,
                Loan_Colleague__c = holder.Id,
                Loan_Start_Datum__c = TODAY - 10,
                Loan_Due_Datum__c = TODAY - 1);
            insert loan;
            Demo_Reservation__c res = new Demo_Reservation__c(
                Reservation_Device__c = dev,
                Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY + 2, // Endpoint des Fensters
                Reservation_End_Date__c = TODAY + 8,
                Reservation_Colleague__c = waiter.Id);
            insert res;

            runBatch();

            for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
                if (n.userId == waiter.Id) {
                    waiterTold = true;
                }
            }
        }
        System.assert(waiterTold, 'AC8 boundary: Start = TODAY + 2 is still inside the window -> warn');
    }

    @isTest
    static void ac8_boundary_startInThreeDays_staysSilent() {
        User holder = mkUser('h3');
        User waiter = mkUser('w3');
        User actor = mkUser('a3');
        insert new List<User>{ holder, waiter, actor };
        insert new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId = actor.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM553_Reservation'].Id),
            new PermissionSetAssignment(AssigneeId = actor.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM468_Loan'].Id)
        };

        Id dev = devId();
        Id cust = custId();
        System.runAs(actor) {
            Loan_Record__c loan = new Loan_Record__c(
                Loan_Devic__c = dev,
                Loan_Colleague__c = holder.Id,
                Loan_Start_Datum__c = TODAY - 10,
                Loan_Due_Datum__c = TODAY - 1);
            insert loan;
            Demo_Reservation__c res = new Demo_Reservation__c(
                Reservation_Device__c = dev,
                Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY + 3, // außerhalb des Fensters
                Reservation_End_Date__c = TODAY + 9,
                Reservation_Colleague__c = waiter.Id);
            insert res;

            runBatch();

            System.assertEquals(0, DemoReservationNotifier.sentInTest.size(),
                'AC8 boundary: Start = TODAY + 3 is outside the window -> silence');
        }
    }

    @isTest
    static void ac8_closedLoan_staysSilent() {
        User actor = mkUser('a4');
        insert actor;
        insert new PermissionSetAssignment(AssigneeId = actor.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM553_Reservation'].Id);

        Id dev = devId();
        Id cust = custId();
        System.runAs(actor) {
            Loan_Record__c loan = new Loan_Record__c(
                Loan_Devic__c = dev,
                Loan_Start_Datum__c = TODAY - 20,
                Loan_Return_Datum__c = TODAY - 2); // Rückgabe gesetzt -> Loan_Is_Open__c = false
            insert loan;
            // Closed loans are excluded by Loan_Is_Open__c = TRUE even if a
            // reservation sits on the device.
            Demo_Reservation__c res = new Demo_Reservation__c(
                Reservation_Device__c = dev,
                Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY,
                Reservation_End_Date__c = TODAY + 5);
            insert res;

            runBatch();

            System.assertEquals(0, DemoReservationNotifier.sentInTest.size(),
                'AC12: closed loans never trigger the warning');
        }
    }
}
