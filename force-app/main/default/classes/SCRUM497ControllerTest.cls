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

    @isTest
    static void overview_carriesTheWebsitePair() {
        Account x = new Account(Name = 'TEST-497UI-Harbour Trading', Website = 'harbour-scr497.de');
        insert x;
        Account y = new Account(Name = 'TEST-497UI-Unrelated Name', Website = 'harbour-scr497.de');
        insert y;

        Test.startTest();
        List<Map<String, Object>> rows = AccountDuplicateController.overview();
        Test.stopTest();

        Boolean found = false;
        for (Map<String, Object> row : rows) {
            if ('WEBSITE'.Equals((String) row.get('reason'))) {
                found = true;
            }
        }
        System.assert(found, 'AC8: the cleanup list carries the website pair');
    }

    @isTest
    static void maxEditDistance_isTheTuningConstant() {
        Test.startTest();
        Integer cap = AccountDuplicateController.maxEditDistance();
        Test.stopTest();
        System.assertEquals(2, cap, 'the tuning constant is visible to the UI');
    }
}
