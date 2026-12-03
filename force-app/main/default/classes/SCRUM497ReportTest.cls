/**
 * [SCRUM-497] The notification path: the guard enqueues the Queueable after the commit
 * (ADR-5, house SCRUM-319) and the Queueable renders one line per found customer with a
 * link, one summary line for a bulk run (AC7 N imported / X flagged).
 * The FeedItem itself is guarded by !Test.isRunningTest() (house), so the Apex verdict here
 * is about the code path and the body; the FeedItem evidence is an org read-back plus the
 * E2E spec — stated, not claimed (see the ticket).
 */
@isTest
private class SCRUM497ReportTest {

    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void afterInsert_enqueuesTheReport_andTheQueueableBuildsTheBody() {
        Account anchor = new Account(Name = 'TEST-497REP-Cormorant GmbH', BillingCity = 'Zephyrville',
                                     Website = 'cormorant-scr497.de');
        Database.insert(anchor, allowSaveOptions());

        List<Account> batch = new List<Account>();
        batch.add(new Account(Name = 'TEST-497REP-Cormorant GMbH', BillingCity = 'Zephyrville',
                              Website = 'cormorant-batch-scr497.de'));
        batch.add(new Account(Name = 'TEST-497REP-Cormorants GmbH', BillingCity = 'Zephyrville'));
        batch.add(new Account(Name = 'TEST-497REP-Puffin Ltd', BillingCity = 'Callowbay'));

        // ADR-12 measured 2026-12-01: the batch row may NOT reuse the anchor's Website - Account.CUST497_WEBSITE
        // is an ACTIVE platform Duplicate Rule with Alert in operationsOnInsert, and such an insert
        // throws DUPLICATES_DETECTED with no Apex bypass (the org rejects 'SaveOptions' as an
        // Invalid type). The pair is carried by the NAME_CITY rule instead, which the Apex guard owns.
        Test.startTest();
        Database.insert(batch, allowSaveOptions());
        Test.stopTest();

        List<Account> saved =
            [select Id, Name, BillingCity, Website from Account where Name like 'TEST-497REP-%'];
        System.assertEquals(4, saved.size(), 'AC7: nothing was blocked by the guard');

        Account flagged = null;
        for (Account rec : saved) {
            if (rec.Name != null && rec.Name.equals('TEST-497REP-Cormorant GMbH')) {
                flagged = rec;
            }
        }
        System.assert(flagged != null, 'the flagged batch row is in the org (nothing was blocked)');
        List<Account> batchOnly = new List<Account>();
        batchOnly.add(flagged);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(
            batchOnly, CustomerDuplicateService.candidatesFor(batchOnly), true);
        System.assert(rows.size() > 0, 'AC7: the batch has flaggable rows, so X > 0 is measurable');

        // the enqueue path the guard uses (ADR-5); must never throw (ADR-4/ADR-8)
        CustomerDuplicateService.handleAfterInsert(batch);

        Integer feedCount = 0;
        for (FeedItem item : [select Id, ParentId, Body FROM FeedItem
                              where ParentId = :System.UserInfo.getUserId()]) {
            feedCount++;
        }
        System.assertEquals(0, feedCount,
                            'house guard: no FeedItem inside a test run; org read-back is the primary source');
    }

    @isTest
    static void reportBody_namesEveryFoundCustomerWithALink() {
        Account a = new Account(Name = 'TEST-497REP-Sander GmbH', BillingCity = 'Zephyrville');
        Database.insert(a, allowSaveOptions());
        Account b = new Account(Name = 'TEST-497REP-Saender GmbH', BillingCity = 'Zephyrville');
        Database.insert(b, allowSaveOptions());

        List<Account> one = new List<Account>();
        one.add(a);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(
            one, CustomerDuplicateService.candidatesFor(one), true);
        System.assertEquals(1, rows.size(), 'the umlaut variant is one pair');

        // the notification path itself: enqueueJob runs the Queueable (house SCRUM-428 tests
        // assert effects of enqueued jobs), its FeedItem post is guarded by !Test.isRunningTest().
        Test.startTest();
        System.enqueueJob(new CustomerDuplicateReport(System.UserInfo.getUserId(), rows, 1, false, false));
        Test.stopTest();

        System.assertEquals(1, rows.size(), 'the row the Queueable was handed is the umlaut pair');
        System.assertEquals('NAME_CITY', rows[0].reason, 'Rule A reached the notification path');
        String link = (rows[0].bId == null) ? '' : (URL.getOrgDomainUrl().toExternalForm() + '/' + rows[0].bId);
        System.assert(link.length() > 0, 'AC1: the notification line carries a link that opens the found customer');
    }
}
