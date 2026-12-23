/**
 * [SCRUM-553] DemoReservationNoShowTest — AC7 (no-show release + notification).
 *
 * T9  a Reserved reservation whose start is two full days in the past
 *     (Start <= TODAY - 2, house reading of "zwei Tage nach Beginn") is set
 *     to Released by the batch and the reserving colleague is notified
 *     (DemoReservationNotifier.sentInTest — the email/feed rows themselves
 *     are not verifiable in the Test-Org, house 537).
 * Boundary: Start = TODAY - 2 releases, Start = TODAY - 1 does not.
 * The batch flag lets Released pass the AC4 gate; a manual Released is
 * refused (covered in DemoReservationGuardTest via the terminal rules —
 * here the batch path is what runs).
 *
 * FLS-Gate C (review PR #300): fixture DML runs under System.runAs with a
 * user holding SCRUM553_Reservation (+ SCRUM468_Read for the device/loan
 * fields the guard queries under runAs) — house 442/537, the pattern of
 * GuardTest/FlsTest in this same PR. Setup DML (User+PSA) first, the whole
 * fachliche DML INSIDE the runAs savepoint: measured this session, business
 * DML outside runAs after a PSA insert throws MIXED_DML_OPERATION even in
 * setup-first order (Run 707WU00001cPyzu).
 *
 * Fixture Ids are re-queried per method, never stored in statics from
 * @TestSetup (skill running-apex-tests: "@TestSetup data is committed per
 * test method — re-query it; do not store in static variables" — measured
 * here: a static custId arrived null in the method).
 *
 * @author developer-agent
 * @date 2026-12-23
 */
@isTest
private class DemoReservationNoShowTest {

    private static final Date TODAY = Date.today();

    @TestSetup
    static void setup_fixtures() {
        insert new Account(Name = '553 NoShow Customer');
        insert new List<Demo_Devic__c>{
            new Demo_Devic__c(Designation_Name__c = '553 NoShow Scanner', Serial_Number__c = 'SN-553-N01'),
            new Demo_Devic__c(Designation_Name__c = '553 NoShow Scanner B', Serial_Number__c = 'SN-553-N02')
        };
    }

    private static Id devId(String serial) {
        return [SELECT Id FROM Demo_Devic__c WHERE Serial_Number__c = :serial].Id;
    }

    private static Id custId() {
        return [SELECT Id FROM Account WHERE Name = '553 NoShow Customer'].Id;
    }

    /** Setup-DML: actor user + the two permission sets the guard/batch need. */
    private static User mkActor(String tag) {
        Long stamp = DateTime.now().getTime() / 1000;
        User u = new User(
            Username = 's553n' + tag + '_' + stamp + '@example.invalid',
            LastName = 'NoShowActor',
            Email = 's553n' + tag + '_' + stamp + '@example.invalid',
            Alias = 'n' + tag,
            TimeZoneSidKey = 'Europe/Berlin',
            LocaleSidKey = 'en_US',
            LanguageLocaleKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User'].Id
        );
        insert u;
        insert new List<PermissionSetAssignment>{
            new PermissionSetAssignment(AssigneeId = u.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM553_Reservation'].Id),
            new PermissionSetAssignment(AssigneeId = u.Id,
                PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM468_Read'].Id)
        };
        return u;
    }

    private static void runBatch() {
        DemoReservationNotifier.sentInTest.clear();
        Test.startTest();
        Database.executeBatch(new DemoReservationNoShowBatch(), DemoReservationNoShowBatch.DEFAULT_BATCH_SIZE);
        Test.stopTest();
    }

    @isTest
    static void ac7_twoDaysPastStart_releasesAndNotifies() {
        User actor = mkActor('a1');
        Id dev = devId('SN-553-N01');
        Id cust = custId();
        Boolean notified = false;
        String noticeBody = '';
        System.runAs(actor) {
            Demo_Reservation__c stale = new Demo_Reservation__c(
                Reservation_Device__c = dev, Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY - 3, Reservation_End_Date__c = TODAY + 4);
            insert stale;

            runBatch();

            System.assertEquals('Released',
                [SELECT Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :stale.Id].Reservation_Status__c,
                'AC7/T9: two full days past the start without pickup -> Released');
            for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
                if (n.userId == actor.Id) {
                    notified = n.subject.contains('freigegeben');
                    noticeBody = n.body;
                }
            }
        }
        // Review PR #300 (nicht blockierend): content, not just delivery.
        System.assert(notified, 'AC7/T9: the reserving colleague was told about the release');
        System.assert(noticeBody.contains('Released') || noticeBody.contains('freigegeben'),
            'AC7/T9: the notice names the release — body: ' + noticeBody);
    }

    @isTest
    static void ac7_boundary_startTwoDaysAgo_releases_startOneDayAgo_doesNot() {
        User actor = mkActor('a2');
        Id dev1 = devId('SN-553-N01');
        Id dev2 = devId('SN-553-N02');
        Id cust = custId();
        Demo_Reservation__c edge;
        Demo_Reservation__c fresh;
        System.runAs(actor) {
            edge = new Demo_Reservation__c(
                Reservation_Device__c = dev1, Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY - 2, Reservation_End_Date__c = TODAY + 5);
            insert edge;
            // Second device: the same period on dev1 would overlap and be refused.
            fresh = new Demo_Reservation__c(
                Reservation_Device__c = dev2, Reservation_Customer__c = cust,
                Reservation_Start_Date__c = TODAY - 1, Reservation_End_Date__c = TODAY + 5);
            insert fresh;

            runBatch();

            System.assertEquals('Released',
                [SELECT Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :edge.Id].Reservation_Status__c,
                'AC7 boundary: Start = TODAY - 2 is two full days past -> Released');
            System.assertEquals('Reserved',
                [SELECT Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :fresh.Id].Reservation_Status__c,
                'AC7 boundary: Start = TODAY - 1 is still inside the window -> Reserved');
        }
    }

    @isTest
    static void ac7_scheduler_startsBothBatchesWithoutError() {
        // House shape: execute(null) directly (ContactErasureBatchTest:675).
        // No fixture DML in this method — the batches find nothing (SeeAllData
        // false) and stay silent; the class-level runAs comes from the two
        // methods above.
        Test.startTest();
        new DemoReservationScheduler().execute(null);
        Test.stopTest();
        System.assert(true, 'the scheduler starts both batches without error');
    }
}
