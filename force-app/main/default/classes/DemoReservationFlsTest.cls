/**
 * [SCRUM-553] DemoReservationFlsTest — T14: who may see and touch a
 * reservation, measured through the running user's own session.
 *
 * Positive  a rep holding SCRUM553_Reservation (+ SCRUM468_Read) reads every
 *           field and may edit Device, Customer, Start, End, Status; Colleague,
 *           Loan and the 4-week formula flag stay system-written.
 * AC2-read  a read-only holder (SCRUM468_Read alone) sees who reserved what
 *           and until when — the conflict must be visible to everyone — but
 *           nothing is updateable.
 * Negative  a user holding none of the sets cannot reach the object at all
 *           (house 468 shape: object access is asserted, the UI half is the
 *           Tester's Playwright test; Apex DML is not blocked by object flags
 *           — measured house 461).
 *
 * House shape (SCRUM468FlsTest): user-mode reads run WITH USER_MODE inside
 * runAs, getDescribe() answers for the RUNNING user so the assertions belong
 * inside runAs, users + PSAs are Setup DML before the runAs blocks.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
@isTest
private class DemoReservationFlsTest {

    private static final Date TODAY = Date.today();

    private static Id devId;
    private static Id custId;
    private static Id resId;

    @TestSetup
    static void setup_fixtures() {
        Account cust = new Account(Name = '553 FLS Customer');
        insert cust;
        custId = cust.Id;
        Demo_Devic__c dev = new Demo_Devic__c(Designation_Name__c = '553 FLS Scanner', Serial_Number__c = 'SN-553-F01');
        insert dev;
        devId = dev.Id;
        Demo_Reservation__c res = new Demo_Reservation__c(
            Reservation_Device__c = devId, Reservation_Customer__c = custId,
            Reservation_Start_Date__c = TODAY + 5, Reservation_End_Date__c = TODAY + 10);
        insert res;
        resId = res.Id;
    }

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('f553' + tag).length() > 8 ? ('f553' + tag).substring(0, 8) : ('f553' + tag);
        User u = new User(
            ProfileId = p.Id, LastName = 'Fls553' + tag, Alias = alias,
            Email = 's553f' + tag + '_' + stamp + '@example.invalid',
            Username = 's553f' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true // Objekt-Edit nicht capped (537)
        );
        insert u; // Setup-DML (MIXED_DML: VOR allem fachlichen)
        return u;
    }

    private static void givePs(User u, List<String> psNames) {
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (String name : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :name LIMIT 1];
            System.assert(ps != null, 'precondition: ' + name + ' is deployed');
            psa.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
        }
        insert psa; // Setup-DML
    }

    // ---- T14 positive: the reserving rep reads and edits what a rep owns ----
    @isTest
    static void t14_rep_readsEverything_editsWhatRepsOwn() {
        User rep = mkUser('rep');
        givePs(rep, new List<String>{ 'SCRUM553_Reservation', 'SCRUM468_Read' });

        System.runAs(rep) {
            List<Demo_Reservation__c> rows = [
                SELECT Id, Reservation_Device__c, Reservation_Customer__c, Reservation_Colleague__c,
                       Reservation_Start_Date__c, Reservation_End_Date__c, Reservation_Status__c,
                       Reservation_Loan__c, Reservation_Upcoming_4W__c
                FROM Demo_Reservation__c WITH USER_MODE
            ];
            System.assertEquals(1, rows.size(), 'T14: the rep sees the reservation');
            System.assertEquals(true, Demo_Reservation__c.SObjectType.getDescribe().isAccessible(),
                'T14: the write set grants object access');
            System.assertEquals(true, Demo_Reservation__c.Reservation_Device__c.getDescribe().isUpdateable(),
                'T14: the device is editable by the rep');
            System.assertEquals(true, Demo_Reservation__c.Reservation_Customer__c.getDescribe().isUpdateable(),
                'T14: the customer is editable by the rep');
            System.assertEquals(true, Demo_Reservation__c.Reservation_Start_Date__c.getDescribe().isUpdateable(),
                'T14: the start date is editable by the rep');
            System.assertEquals(true, Demo_Reservation__c.Reservation_End_Date__c.getDescribe().isUpdateable(),
                'T14: the end date is editable by the rep');
            System.assertEquals(true, Demo_Reservation__c.Reservation_Status__c.getDescribe().isUpdateable(),
                'T14: the status is editable by the rep (cancel = status change, AC4)');
            System.assertEquals(false, Demo_Reservation__c.Reservation_Colleague__c.getDescribe().isUpdateable(),
                'T14: the colleague is system-written (guard default)');
            System.assertEquals(false, Demo_Reservation__c.Reservation_Loan__c.getDescribe().isUpdateable(),
                'T14: the loan link is system-written (pickup flow)');
            System.assertEquals(false, Demo_Reservation__c.Reservation_Upcoming_4W__c.getDescribe().isUpdateable(),
                'T14: the formula flag is not editable');
        }
    }

    // ---- AC2 read half: a read-only colleague sees who and until when ------
    @isTest
    static void ac2_readOnlyHolder_seesWhoAndUntilWhen() {
        User reader = mkUser('read');
        givePs(reader, new List<String>{ 'SCRUM468_Read' });

        System.runAs(reader) {
            List<Demo_Reservation__c> rows = [
                SELECT Reservation_Colleague__c, Reservation_End_Date__c, Reservation_Status__c
                FROM Demo_Reservation__c WITH USER_MODE
            ];
            System.assertEquals(1, rows.size(),
                'AC2: every internal user sees the reservations (conflict visibility)');
            System.assertNotEquals(null, rows[0].Reservation_Colleague__c,
                'AC2: and who holds the device');
            System.assertNotEquals(null, rows[0].Reservation_End_Date__c,
                'AC2: and until when');
            System.assertEquals(false, Demo_Reservation__c.Reservation_Status__c.getDescribe().isUpdateable(),
                'AC2: reading grants no edit — writing lives in SCRUM553_Reservation');
        }
    }

    // ---- T14 negative: no set, no object ------------------------------------
    @isTest
    static void t14_userWithoutSets_cannotReachTheObject() {
        User outsider = mkUser('out');

        Boolean accessible = true;
        System.runAs(outsider) {
            accessible = Demo_Reservation__c.SObjectType.getDescribe().isAccessible();
        }
        System.assertEquals(false, accessible,
            'T14: a user holding none of the sets cannot reach Demo_Reservation__c');
    }
}
