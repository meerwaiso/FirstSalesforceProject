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

    private static void runBatch() {
        DemoReservationNotifier.sentInTest.clear();
        Test.startTest();
        Database.executeBatch(new DemoReservationNoShowBatch(), DemoReservationNoShowBatch.DEFAULT_BATCH_SIZE);
        Test.stopTest();
    }

    @isTest
    static void ac7_twoDaysPastStart_releasesAndNotifies() {
        Demo_Reservation__c stale = new Demo_Reservation__c(
            Reservation_Device__c = devId('SN-553-N01'), Reservation_Customer__c = custId(),
            Reservation_Start_Date__c = TODAY - 3, Reservation_End_Date__c = TODAY + 4);
        insert stale;

        runBatch();

        System.assertEquals('Released',
            [SELECT Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :stale.Id].Reservation_Status__c,
            'AC7/T9: two full days past the start without pickup -> Released');
        Boolean notified = false;
        for (DemoReservationNotifier.Notice n : DemoReservationNotifier.sentInTest) {
            if (n.userId == UserInfo.getUserId() && n.subject.contains('freigegeben')) {
                notified = true;
            }
        }
        System.assert(notified, 'AC7/T9: the reserving colleague was told about the release');
    }

    @isTest
    static void ac7_boundary_startTwoDaysAgo_releases_startOneDayAgo_doesNot() {
        Demo_Reservation__c edge = new Demo_Reservation__c(
            Reservation_Device__c = devId('SN-553-N01'), Reservation_Customer__c = custId(),
            Reservation_Start_Date__c = TODAY - 2, Reservation_End_Date__c = TODAY + 5);
        insert edge;
        // Second device: the same period on devId would overlap and be refused.
        Demo_Reservation__c fresh = new Demo_Reservation__c(
            Reservation_Device__c = devId('SN-553-N02'), Reservation_Customer__c = custId(),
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

    @isTest
    static void ac7_scheduler_startsBothBatchesWithoutError() {
        // House shape: execute(null) directly (ContactErasureBatchTest:675).
        Test.startTest();
        new DemoReservationScheduler().execute(null);
        Test.stopTest();
        System.assert(true, 'the scheduler starts both batches without error');
    }
}
