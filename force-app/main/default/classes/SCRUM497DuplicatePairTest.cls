/**
 * [SCRUM-497] Pure pairing test — SOQL-free and DML-free (ADR-6, house SCRUM-428:
 * pure builder separated from the impure sender). Fixtures are transient sObjects.
 * AC2 umlaut folding, AC3 website rule, AC4 the falsifiable 0-hit case.
 */
@isTest
private class SCRUM497DuplicatePairTest {

    @isTest
    static void umlautFold_countsAsOnePair() {
        Account a = new Account(Name = 'TEST-SCRUM497-Müller GmbH', BillingCity = 'Zephyrville');
        Account b = new Account(Name = 'TEST-SCRUM497-Mueller GmbH', BillingCity = 'Zephyrville');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(1, rows.size(), 'Müller GmbH and Mueller GmbH in one city must be 1 pair');
        System.assertEquals('NAME_CITY', rows[0].reason, 'Rule A hit');
    }

    @isTest
    static void spacingAndCase_areTheSameName() {
        Account a = new Account(Name = 'TEST-SCRUM497-MUELLER  GMBH', BillingCity = 'Zephyrville');
        Account b = new Account(Name = 'TEST-SCRUM497-Mueller GmbH', BillingCity = 'Zephyrville');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(1, rows.size(), 'case and inner spaces must not split a name');
    }

    @isTest
    static void editDistanceTwo_countsAsSimilar() {
        Account a = new Account(Name = 'TEST-SCRUM497-Muller GmbH', BillingCity = 'Zephyrville');
        Account b = new Account(Name = 'TEST-SCRUM497-Mueller GmbH', BillingCity = 'Zephyrville');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(1, rows.size(), 'one missing letter is within MAX_EDIT_DISTANCE');
    }

    @isTest
    static void websiteRule_hitsWithoutTheNameRule() {
        Account a = new Account(Name = 'TEST-SCRUM497-Alpha Consulting', BillingCity = 'Zephyrville',
                                Website = 'mueller.de');
        Account b = new Account(Name = 'TEST-SCRUM497-Beta Services', BillingCity = 'Riverton',
                                Website = 'https://www.mueller.de/');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(1, rows.size(), 'same website, unrelated name and city: Rule B only');
        System.assertEquals('WEBSITE', rows[0].reason, 'Rule B hit');
    }

    @isTest
    static void clearlyDifferentCustomers_neverProduceARow() {
        Account a = new Account(Name = 'TEST-SCRUM497-Northwind Traders', BillingCity = 'Zephyrville',
                                Website = 'northwind.de');
        Account b = new Account(Name = 'TEST-SCRUM497-Vertex Supplies', BillingCity = 'Riverton',
                                Website = 'vertex.de');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(0, rows.size(), 'AC4: clearly different customers must yield 0 rows');
    }

    @isTest
    static void blankCity_neverFiresTheNameRule() {
        Account a = new Account(Name = 'TEST-SCRUM497-Vertex Supplies', BillingCity = 'Zephyrville');
        Account b = new Account(Name = 'TEST-SCRUM497-Vertex Supplies');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(0, rows.size(), 'ADR-9: Rule A needs both cities non-blank');
    }

    // Rule C (PO comment 24132): both cities blank AND names identical after normalisation.
    @isTest
    static void noCityIdenticalName_countsAsAPair() {
        Account a = new Account(Name = 'TEST-497P-Lark GmbH');
        Account b = new Account(Name = 'TEST-497P-LARK  gmbh');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(1, rows.size(), 'Rule C: identical normalised name and no city on either side');
        System.assertEquals('NAME_NO_CITY', rows[0].reason, 'Rule C carries its own token for the per-rule count');
    }

    @isTest
    static void similarName_bothCitiesBlank_neverFires() {
        Account a = new Account(Name = 'TEST-497P-Lark GmbH');
        Account b = new Account(Name = 'TEST-497P-Larker GmbH');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(0, rows.size(), 'Rule C has no edit-distance slack: merely similar is not a pair');
    }

    @isTest
    static void sameName_twoDifferentCities_isNotAPair() {
        Account a = new Account(Name = 'TEST-497P-Lark GmbH', BillingCity = 'Zephyrville', Website = 'lark-a.de');
        Account b = new Account(Name = 'TEST-497P-Lark GmbH', BillingCity = 'Riverton', Website = 'lark-b.de');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(0, rows.size(), 'PO AC4 line: identical name, two different cities, different website');
    }

    @isTest
    static void nameTooShort_neverFires() {
        Account a = new Account(Name = 'ABC', BillingCity = 'Zephyrville');
        Account b = new Account(Name = 'ABD', BillingCity = 'Zephyrville');
        List<Account> left = new List<Account>();
        left.add(a);
        List<Account> right = new List<Account>();
        right.add(b);
        List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(left, right, false);
        System.assertEquals(0, rows.size(), 'shorter name below 4 chars is not similar');
    }
}
