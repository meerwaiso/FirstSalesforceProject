/**
 * [SCRUM-497] The LWC entry points must return the pairs of the ONE rule implementation
 * (ADR-6), each with a link that opens the found customer (AC1, AC8) — and the pre-save
 * surface must find the umlaut pair without ever saving a record (AC1 literal reading).
 * Fixtures only (313 of 324 live customers carry no city, measured 2026-12-01).
 */
@isTest
private class SCRUM497ControllerTest {

    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void precheck_findsTheUmlautPair_andSavesNothing() {
        Account anchor = new Account(Name = 'TEST-497UI-Kestrel GmbH', BillingCity = 'Zephyrville',
                                     Website = 'kestrel.de');
        Database.insert(anchor, allowSaveOptions());
        Id anchorId = anchor.Id;

        Test.startTest();
        List<Map<String, Object>> rows = AccountDuplicateController.precheck(
            'TEST-497UI-Kesterel GmbH', 'Zephyrville', null);
        Test.stopTest();

        System.assertEquals(1, rows.size(), 'AC2: the typed spelling variant finds the existing customer');
        Map<String, Object> row = rows[0];
        System.assertEquals('TEST-497UI-Kesterel GmbH', row.get('aName'), 'the typed candidate is a');
        System.assertEquals('TEST-497UI-Kestrel GmbH', row.get('bName'), 'the found existing customer is b');
        System.assertEquals('NAME_CITY', row.get('reason'), 'Rule A hit');
        String link = (String) row.get('link');
        System.assert(link != null && link.length() > 0, 'AC1: every found customer carries a link');
        System.assert(link.indexOf((String) anchorId) >= 0, 'AC1: the link opens exactly that customer');

        // the pre-save surface must not have created a record (ADR-2, AC9)
        List<Account> typed =
            [select Id, Name from Account where Name = 'TEST-497UI-Kesterel GmbH'];
        System.assertEquals(0, typed.size(), 'the pre-save check saves nothing');
    }

    @isTest
    static void precheck_saysNothing_onACloseMiss_andTheRecordSavesSilently() {
        Account solo = new Account(Name = 'TEST-497UI-Solo GmbH', BillingCity = 'Zephyrton',
                                   Website = 'solo-zephyr.de');
        Database.insert(solo, allowSaveOptions());

        Test.startTest();
        // Candidate: same city, but a different website and a name edit distance far
        // above maxEditDistance (2) — no rule may call this a probable pair.
        List<Map<String, Object>> rows = AccountDuplicateController.precheck(
            'TEST-497UI-Solo Industries GmbH', 'Zephyrton', 'other-site.de');
        Test.stopTest();

        System.assertEquals(0, rows.size(),
            'AC1a-prime negative: a non-matching candidate lists no rows — '
            + 'if rules silently matched everything, this row would not be zero');

        // Saving that candidate must be silent: no exception, exactly one record stored
        // (AC1/ADR-2: the check warns, it never blocks — and here it does not even warn).
        Account candidate = new Account(Name = 'TEST-497UI-Solo Industries GmbH',
                                        BillingCity = 'Zephyrton', Website = 'other-site.de');
        Database.insert(candidate, allowSaveOptions());

        List<Account> stored =
            [select Id, Name from Account where Name = 'TEST-497UI-Solo Industries GmbH'];
        System.assertEquals(1, stored.size(),
            'the non-matching customer saves silently, unwarned and unblocked');

        // the two fixtures belong to no live customer: keep them out of the org.
        List<Account> fixtures = new List<Account>{ solo, candidate };
        for (Account rec : fixtures) {
            delete rec;
        }
    }

    @isTest
    static void forRecord_listsTheTwinsOfThatRecord() {
        Account a = new Account(Name = 'TEST-497UI-Wren GmbH', BillingCity = 'Zephyrville');
        Database.insert(a, allowSaveOptions());
        Account b = new Account(Name = 'TEST-497UI-Wren GMbH', BillingCity = 'Zephyrville');
        Database.insert(b, allowSaveOptions());
        Account c = new Account(Name = 'TEST-497UI-Wren GmbH', BillingCity = 'Riverton');
        Database.insert(c, allowSaveOptions());

        Test.startTest();
        List<Map<String, Object>> rows = AccountDuplicateController.forRecord(a.Id);
        Test.stopTest();

        System.assertEquals(1, rows.size(), 'AC6: the edited record finds its twin, never itself');
        System.assertEquals('NAME_CITY', rows[0].get('reason'), 'Rule A');
        System.assert(((String) rows[0].get('link')).indexOf((String) b.Id) >= 0,
                            'the link opens the twin');
    }

    // R6 semantics of the cleanup list: pairs another ticket left behind are counted and
    // their family named, never listed as hand work; a pair of ordinary customers IS listed,
    // and the listed row carries the link the colleague opens (R5).
    // The ordinary-looking pair (ZZ497B) is created and deleted inside this test, so the
    // live pair counts the Tester measures stay where they were.
    @isTest
    static void cleanupList_listsTheBusinessPair_countsTheFixturePair() {
        Account businessA = new Account(Name = 'ZZ497B Spedition Alpha', BillingCity = 'Zephyrville');
        Database.insert(businessA, allowSaveOptions());
        Account businessB = new Account(Name = 'ZZ497B Spedition Alph', BillingCity = 'Zephyrville');
        Database.insert(businessB, allowSaveOptions());
        // ADR-12 measured 2026-12-01: Account.CUST497_WEBSITE is an ACTIVE platform Duplicate Rule
        // with Alert in operationsOnInsert, so an Apex insert of a WEBSITE pair throws
        // DUPLICATES_DETECTED, and there is no Apex bypass ('Invalid type: SaveOptions' from the
        // org). The fixture pair is therefore a NAME_CITY pair: distinct websites, similar names.
        Account fixtureA = new Account(Name = 'TEST-497UI-Harbour Trading',
                                       BillingCity = 'Zephyrville', Website = 'harbour-scr497.de');
        Database.insert(fixtureA, allowSaveOptions());
        Account fixtureB = new Account(Name = 'TEST-497UI-Harbour Tradling',
                                       BillingCity = 'Zephyrville', Website = 'unrelated-scr497.de');
        Database.insert(fixtureB, allowSaveOptions());

        Test.startTest();
        Map<String, Object> statsMap = AccountDuplicateController.cleanupList();
        Test.stopTest();

        List<Map<String, Object>> rows = (List<Map<String, Object>>) statsMap.get('rows');
        Integer listed = 0;
        String listedLink = '';
        Integer fixtureCounted = 0;
        String families = '';
        try {
            for (Map<String, Object> row : rows) {
                String aName = (String) row.get('aName');
                String bName = (String) row.get('bName');
                String aReason = (row.get('reason') != null) ? (String) row.get('reason') : '';
                Boolean fixtureInList = (aName != null && aName.indexOf('TEST-497UI') == 0)
                                        || (bName != null && bName.indexOf('TEST-497UI') == 0);
                System.assert(!fixtureInList,
                    'AC8: a fixture pair is never hand work in the list, whatever the reason ('
                    + aReason + ')');
                if (aName != null && aName.indexOf('ZZ497B') == 0
                                        && bName != null && bName.indexOf('ZZ497B') == 0) {
                    listed++;
                    listedLink = (String) row.get('link');
                }
            }
            fixtureCounted = (Integer) statsMap.get('fixtureRows');
            families = (String) statsMap.get('fixtureFamilies');
            System.assertEquals(1, listed, 'AC8: the pair of ordinary customers is listed');
            System.assert(listedLink.indexOf((String) businessB.Id) >= 0,
                            'R5: the listed row links the existing customer');
            System.assert(fixtureCounted >= 1,
                'R6: the fixture pair is counted, so a hidden pair is never mistaken for none');
            System.assert(families != null && families.contains('test'),
                'R6: the family that was excluded is named on the page');
        } finally {
            // the two ordinary-looking records belong to no live customer: remove them so the
            // live pair counts the Tester measures stay where they were
            List<Account> leftBusiness =
                [select Id from Account where Name IN ('ZZ497B Spedition Alpha', 'ZZ497B Spedition Alph')];
            for (Account rec : leftBusiness) {
                delete rec;
            }
        }
    }

    @isTest
    static void precheck_flagOnEmitsNothing_forTheSameProbablePair() {
        Account anchor = new Account(Name = 'TEST-497UI-Flag_anchor', BillingCity = 'Flagton',
                                     Website = 'flag-city.de');
        Database.insert(anchor, allowSaveOptions());

        Test.startTest();
        // SAME input the flag-off pair test uses (same city => probable pair by the
        // city rule), but platformAlerts=true — the Prod shape. The discriminating
        // assertion: pairs are computed (the flag-off test lists them) yet the create
        // path emits ZERO rows. If the flag were ignored, this would not be zero.
        List<Map<String, Object>> suppressed =
            AccountDuplicateController.precheck(
                'TEST-497UI-Flag_cre', 'Flagton', 'flag-city.de', true);
        List<Map<String, Object>> shown =
            AccountDuplicateController.precheck(
                'TEST-497UI-Flag_cre', 'Flagton', 'flag-city.de', false);
        Test.stopTest();

        System.assertEquals(0, suppressed.size(),
            'ADR-14/AC14: with platformAlerts=true the create path emits no rows — '
            + 'the platform alert is the single warning');
        System.assertEquals(true, shown.size() > 0,
            'the SAME input with the flag off lists the pair — the flag decides, '
            + 'a broken rule would make both sides zero');

        List<Account> fixtures = new List<Account>{ anchor };
        for (Account rec : fixtures) {
            delete rec;
        }
    }

    @isTest
    static void cleanupList_printsItsOwnBounds() {
        Test.startTest();
        Map<String, Object> statsMap = AccountDuplicateController.cleanupList();
        Test.stopTest();

        List<Map<String, Object>> rows = (List<Map<String, Object>>) statsMap.get('rows');
        System.assertEquals(2000, (Integer) statsMap.get('limit'), 'the row cap is printed, not hidden');
        System.assertEquals(50, (Integer) statsMap.get('maxBucket'), 'the bucket cap is printed');
        System.assertEquals(true, (Boolean) statsMap.get('truncated')
                                 == (rows.size() >= 2000),
                            'truncated only says what the cap did');
    }

    @isTest
    static void maxEditDistance_isTheTuningConstant() {
        Test.startTest();
        Integer cap = AccountDuplicateController.maxEditDistance();
        Test.stopTest();
        System.assertEquals(2, cap, 'the tuning constant is visible to the UI');
    }

}
