/**
 * [SCRUM-497] The LWC entry points must return the pairs of the ONE rule implementation
 * (ADR-6), each with a link that opens the found customer (AC1, AC8) — and the pre-save
 * surface must find the umlaut pair without ever saving a record (AC1 literal reading).
 * Fixtures only (313 of 324 live customers carry no city, measured 2026-12-01).
 */
@isTest
private class SCRUM497ControllerTest {

    @isTest
    static void precheck_findsTheUmlautPair_andSavesNothing() {
        Account anchor = new Account(Name = 'TEST-497UI-Kestrel GmbH', BillingCity = 'Zephyrville',
                                     Website = 'kestrel.de');
        insert anchor;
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
    static void forRecord_listsTheTwinsOfThatRecord() {
        Account a = new Account(Name = 'TEST-497UI-Wren GmbH', BillingCity = 'Zephyrville');
        insert a;
        Account b = new Account(Name = 'TEST-497UI-Wren GMbH', BillingCity = 'Zephyrville');
        insert b;
        Account c = new Account(Name = 'TEST-497UI-Wren GmbH', BillingCity = 'Riverton');
        insert c;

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
        insert businessA;
        Account businessB = new Account(Name = 'ZZ497B Spedition Alph', BillingCity = 'Zephyrville');
        insert businessB;
        // ADR-12 measured 2026-12-01: Account.CUST497_WEBSITE is an ACTIVE platform Duplicate Rule
        // with Alert in operationsOnInsert, so an Apex insert of a WEBSITE pair throws
        // DUPLICATES_DETECTED, and there is no Apex bypass ('Invalid type: SaveOptions' from the
        // org). The fixture pair is therefore a NAME_CITY pair: distinct websites, similar names.
        Account fixtureA = new Account(Name = 'TEST-497UI-Harbour Trading',
                                       BillingCity = 'Zephyrville', Website = 'harbour-scr497.de');
        insert fixtureA;
        Account fixtureB = new Account(Name = 'TEST-497UI-Harbour Tradling',
                                       BillingCity = 'Zephyrville', Website = 'unrelated-scr497.de');
        insert fixtureB;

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

    @isTest
    static void platformRule_alertsBeforeSave_theApexInsertIsRejected() {
        Account first = new Account(Name = 'TEST-497PLAT Spedition Beta', BillingCity = 'Zephyrville',
                                    Website = 'plat-scr497.de');
        insert first;

        Boolean rejected = false;
        String message = '';
        // MIXED_DML: the inserts are setup DML and must stay before Test.startTest().
        Account second = new Account(Name = 'TEST-497PLAT Spedition Betb', BillingCity = 'Zephyrville',
                                     Website = 'plat-scr497.de');
        try {
            insert second;
        } catch (DmlException e) {
            rejected = true;
            message = e.getMessage();
        }
        Test.startTest();
        Test.stopTest();

        // Measured 2026-12-01: the active Duplicate Rule Account.CUST497_WEBSITE answers before the
        // record exists. In Apex the answer is a rejection (AC5's "allows saving" only exists in the
        // UI); there is no Apex bypass (the org rejects SaveOptions as a type) and no way to read
        // the match list (getDuplicateRuleMatches does not exist on DmlException here).
        System.assertEquals(true, rejected,
            'AC5 measured in Apex: a website duplicate is rejected before the record exists');
        System.assert(message.indexOf('Wahrscheinliche') >= 0,
            'the alert text of the deployed rule is the message the user sees');

        List<Account> survivor = [select Name from Account where Website = 'plat-scr497.de'
                                                    and Name like 'TEST-497PLAT%'];
        System.assertEquals(1, survivor.size(),
            'only the first record exists, the duplicate was never saved');

        // Cleanup: the fixtures never stay in the org.
        delete survivor;
        List<Account> rest = [select Id from Account where Website = 'plat-scr497.de'];
        delete rest;
    }
}
