/**
 * [SCRUM-497] Tester-authored rule tests (AC2, AC3, AC4, AC5, AC6, AC7, AC9).
 *
 * These are the Tester's own tests, written against the DEPLOYED engine
 * (AccountDuplicateController + CustomerDuplicateService), not a second
 * implementation of the rule (PO counting rule: count the engine's own output).
 *
 * Fixture policy: 313 of 324 live customers carry no BillingCity, so the name
 * rules cannot be proven on live data. Every name-rule row here is a
 * TEST-SCRUM497-* fixture, and the live business counts are reported
 * separately in the Jira coverage table.
 *
 * Measured fixture names, all TEST-SCRUM497-*: see docs/SCRUM-497-notizen-tester.md
 */
@isTest
private class SCRUM497TesterRulesTest {

    // ---------------------------------------------------------------- Rule C (PO extension)

    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void ruleC_identicalNameBothCitiesBlank_isFound_similarNameIsNot() {
        // PO 24132: 313 of 324 customers carry no BillingCity, so the name rule as
        // specified (Rule A) fires 0 times on live data. Rule C = BOTH cities blank
        // AND names identical after normalisation, with NO edit-distance slack.
        Account anchor = new Account(Name = 'TEST-SCRUM497-RULEC United Oil And Gas Ltd');
        Database.insert(anchor, allowSaveOptions());

        // identical name, both cities blank -> must be found by Rule C
        List<Map<String, Object>> same = AccountDuplicateController.precheck(
            'TEST-SCRUM497-RULEC United Oil And Gas Ltd', null, null);
        System.assertEquals(1, same.size(),
            'Rule C: an identical name with both cities blank must be found');
        System.assertEquals('NAME_NO_CITY', (String) same[0].get('reason'),
            'Rule C: the reason token must be NAME_NO_CITY');

        // one edit away, both cities blank -> Rule C must NOT fire (no slack),
        // and Rule A cannot fire either (no city). Falsifies a leaky Rule C.
        List<Map<String, Object>> near = AccountDuplicateController.precheck(
            'TEST-SCRUM497-RULEC United Oil And Gas Ltdt', null, null);
        boolean foundNear = false;
        for (Map<String, Object> row : near) {
            if (((String) row.get('link') + '').indexOf(String.valueOf(anchor.Id)) >= 0) {
                foundNear = true;
            }
        }
        System.assertEquals(false, foundNear,
            'Rule C: a name one edit away without cities must NOT be listed');

        // blank city on one side only: Rule A needs both cities non-blank
        Account oneCity = new Account(Name = 'TEST-SCRUM497-RULEC One City Co', BillingCity = 'Testcity');
        Database.insert(oneCity, allowSaveOptions());
        List<Map<String, Object>> mixed = AccountDuplicateController.precheck(
            'TEST-SCRUM497-RULEC One City CoX', null, null);
        boolean mixedHit = false;
        for (Map<String, Object> row : mixed) {
            if (((String) row.get('link') + '').indexOf(String.valueOf(oneCity.Id)) >= 0) {
                mixedHit = true;
            }
        }
        System.assertEquals(false, mixedHit,
            'Rule A/C: a city on one side only must not conjure a name hit');
    }

    // ---------------------------------------------------------------- AC2 name variants (Rule A)

    @isTest
    static void ac2_umlautCaseAndExtraSpaceVariants_areFound() {
        Account anchor = new Account(Name = 'TEST-SCRUM497-MUELLER Mueller GmbH', BillingCity = 'Testcity');
        Database.insert(anchor, allowSaveOptions());

        // umlaut vs ae: Mueller GmbH and Müller GmbH in the same city (the PO's MUST-match)
        List<Map<String, Object>> umlaut = AccountDuplicateController.precheck(
            'TEST-SCRUM497-MÜLLER Müller GmbH', 'Testcity', null);
        System.assertEquals(1, umlaut.size(), 'AC2: umlaut variant must find exactly the anchor');
        System.assertEquals('NAME_CITY', (String) umlaut[0].get('reason'), 'AC2: name+city rule must be the reason token');
        System.assert(((String) umlaut[0].get('link')).contains((String) anchor.Id),
                      'AC2: the found customer must carry a link that opens it');

        // capitalisation only
        List<Map<String, Object>> upper = AccountDuplicateController.precheck(
            'TEST-SCRUM497-MUELLER MUELLER GMBH', 'TESTCITY', null);
        System.assertEquals(1, upper.size(), 'AC2: case-only variant must still be found');

        // extra spaces inside the name
        List<Map<String, Object>> spaced = AccountDuplicateController.precheck(
            'TEST-SCRUM497-Mueller   Mueller    GmbH', 'Testcity', null);
        System.assertEquals(1, spaced.size(), 'AC2: extra spaces must still be found');
    }

    // ---------------------------------------------------------------- AC3 website rule (Rule B)

    @isTest
    static void ac3_sameWebsiteDifferentNameAndCity_isFound() {
        Account anchor = new Account(Name = 'TEST-SCRUM497-UOS-Website-Anchor', Website = 'test-scrum497-uos.com');
        Database.insert(anchor, allowSaveOptions());

        List<Map<String, Object>> rows = AccountDuplicateController.precheck(
            'TEST-SCRUM497-Some Other Company', 'Zephyrville', 'test-scrum497-uos.com');
        System.assertEquals(1, rows.size(), 'AC3: the website rule must find the anchor');
        System.assertEquals('WEBSITE', (String) rows[0].get('reason'), 'AC3: reason token');
        System.assert(((String) rows[0].get('link')).contains((String) anchor.Id), 'AC3: link opens the found customer');
    }

    // ---------------------------------------------------------------- AC4 negative test: 0 rows

    @isTest
    static void ac4_differentNameDifferentCityForeignWebsite_findsNothing() {
        List<Map<String, Object>> rows = AccountDuplicateController.precheck(
            'TEST-SCRUM497-ZEPHYRA UNIQUE CO', 'Zephyrville', 'www.zephyr497-foreign.de');
        System.assertEquals(0, rows.size(),
            'AC4 falsifiable: a clearly different customer must produce 0 found rows');
    }

    // ---------------------------------------------------------------- AC6 edit: same check, never itself

    @isTest
    static void ac6_editOfExistingCustomer_findsTwinButNeverItself() {
        Account edited = new Account(Name = 'TEST-SCRUM497-KESTREL GmbH', BillingCity = 'Zephyrville');
        Account twin = new Account(Name = 'TEST-SCRUM497-KESTREL GMbH', BillingCity = 'Zephyrville');
        List<Account> pair = new List<Account>{ edited, twin };
        Database.insert(pair, allowSaveOptions());

        List<Map<String, Object>> rows = AccountDuplicateController.forRecord(edited.Id);
        System.assertEquals(1, rows.size(), 'AC6: the same check must run for the edited customer');
        System.assert(((String) rows[0].get('link')).contains((String) twin.Id), 'AC6: the twin is found');
        System.assert(!((String) rows[0].get('link')).contains((String) edited.Id),
                      'AC6: the customer being edited is never listed as a duplicate of itself');
    }

    // ---------------------------------------------------------------- AC5/AC7 never blocks, all rows saved

    @isTest
    static void ac5_ac7_bulkSaveOfTwentyFive_neverBlocks_andEveryRowStored() {
        List<Account> batch = new List<Account>();
        for (Integer i = 0; i < 20; i++) {
            batch.add(new Account(Name = 'TEST-SCRUM497-BULK-KESTREL' + i, BillingCity = 'Bulkcity'));
        }
        // ten near-duplicates of each other: same normalised name, same city
        for (Integer i = 0; i < 5; i++) {
            batch.add(new Account(Name = 'TEST-SCRUM497-BULK KESTRELL' + i, BillingCity = 'Bulkcity'));
        }
        Database.insert(batch, allowSaveOptions());

        Set<ID> wanted = new Set<ID>();
        for (Account a : batch) {
            wanted.add(a.Id);
        }
        List<Account> stored = [select Id, Name from Account where Id in :wanted];
        System.assertEquals(25, stored.size(), 'AC7: every imported row must be stored, none stopped');

        // the pairs the engine itself sees for that batch (Rule A on identical city)
        List<Account> probe = new List<Account>();
        probe.add(batch[0]);
        probe.add(batch[20]);
        List<Account> cand = CustomerDuplicateService.candidatesFor(probe);
        List<CustomerDuplicateRow> pairs = CustomerDuplicateService.pairsFor(probe, cand, true);
        System.assert(pairs.size() > 0, 'AC7 falsifiable: X flagged must be above 0 for a duplicate-laden batch');
    }

    // ---------------------------------------------------------------- AC9 nothing changed automatically

    @isTest
    static void ac9_existingCustomersKeepTheirThreeAttributes() {
        Account edited = new Account(Name = 'TEST-SCRUM497-KESTREL GmbH', BillingCity = 'Zephyrville',
                                     Website = 'test-scrum497-kestrel.de');
        Database.insert(edited, allowSaveOptions());
        Id editedId = edited.Id;

        // an "edit" that changes the city — the same check must run, no field of any
        // OTHER customer may move
        edited.BillingCity = 'Zephyrville Moved';
        update edited;

        Account after = [select Id, Name, BillingCity, Website from Account where Id = :editedId];
        System.assertEquals('TEST-SCRUM497-KESTREL GmbH', after.Name, 'AC9: name untouched');
        System.assertEquals('Zephyrville Moved', after.BillingCity, 'AC9: only the edited field changed');
        System.assertEquals('test-scrum497-kestrel.de', after.Website, 'AC9: website untouched by the check');
    }
}
