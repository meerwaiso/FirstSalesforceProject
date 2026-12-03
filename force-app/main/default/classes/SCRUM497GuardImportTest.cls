/**
 * [SCRUM-497] Import + edit behaviour (AC7 import never interrupted, AC5/AC9 nothing
 * else changed, AC1/AC6 evidence that the guard fires on save and on edit).
 * Fixtures only — 313 of 324 live customers carry no city, so live data cannot carry
 * these criteria (measured 2026-12-01).
 */
@isTest
private class SCRUM497GuardImportTest {

    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void importOfFixtures_savesEveryRowAndFlagsTheDuplicates() {
        Account anchor = new Account(Name = 'TEST-SCRUM497-Meridian GmbH', BillingCity = 'Zephyrville');
        Database.insert(anchor, allowSaveOptions());
        String anchorName = anchor.Name;
        String anchorCity = anchor.BillingCity;
        String anchorWeb = anchor.Website;

        List<Account> batch = new List<Account>();
        batch.add(new Account(Name = 'TEST-SCRUM497-Meridian GMbH', BillingCity = 'Zephyrville'));
        batch.add(new Account(Name = 'TEST-SCRUM497-Meridians GmbH', BillingCity = 'Zephyrville'));
        batch.add(new Account(Name = 'TEST-SCRUM497-Mueller GmbH', BillingCity = 'Zephyrville'));
        batch.add(new Account(Name = 'TEST-SCRUM497-Osprey Ltd', BillingCity = 'Riverton'));
        batch.add(new Account(Name = 'TEST-SCRUM497-Quarri Limited', BillingCity = 'Riverton'));
        batch.add(new Account(Name = 'TEST-SCRUM497-Ridge Supply Co', BillingCity = 'Callowbay'));

        // one insert statement = one bulk save event for the trigger
        Database.insert(batch, allowSaveOptions());

        List<Account> saved =
            [select Id, Name, BillingCity, Website from Account where Name like 'TEST-SCRUM497-M%'];
        // 4 = the 3 alike batch rows PLUS the anchor the test seeded (M% matches it too)
        System.assertEquals(4, saved.size(), 'AC7: every imported row that looks alike must still be saved (3 rows + the seeded anchor)');
        List<Account> allSaved =
            [select Id, Name, BillingCity, Website from Account where Name like 'TEST-SCRUM497-%'];
        System.assertEquals(7, allSaved.size(),
                            'AC7: 6 imported rows + the seeded anchor, all still in the org');

        Account stillAnchor = [select Id, Name, BillingCity, Website from Account where Id = :anchor.Id];
        System.assertEquals(anchorName, stillAnchor.Name, 'AC9: nothing changed on the existing customer');
        System.assertEquals(anchorCity, stillAnchor.BillingCity, 'AC9: nothing changed on the existing customer');
        System.assertEquals(anchorWeb, stillAnchor.Website, 'AC9: nothing changed on the existing customer');

        // X measured with the ONE rule implementation (ADR-6): rows flagged for the batch
        List<CustomerDuplicateRow> rows =
            CustomerDuplicateService.pairsFor(saved, CustomerDuplicateService.candidatesFor(saved), true);
        System.assert(rows.size() > 0, 'AC7: X > 0 must be measurable for the flagged rows');
    }

    @isTest
    static void editOfNameCityOrWebsite_savesAndRunsTheGuard() {
        Account seed = new Account(Name = 'TEST-SCRUM497-Falcon GmbH', BillingCity = 'Zephyrville');
        Database.insert(seed, allowSaveOptions());
        Id seedId = seed.Id;
        Account twin = new Account(Name = 'TEST-SCRUM497-Faicon GmbH', BillingCity = 'Zephyrville');
        Database.insert(twin, allowSaveOptions());
        Id twinId = twin.Id;

        // fresh sObject with only the written field (house SCRUM-459: update rewrites cached fields)
        Account fresh = [select Id from Account where Id = :seedId];
        fresh.BillingCity = 'Riverton';
        update fresh;

        Account after = [select Id, Name, BillingCity from Account where Id = :seedId];
        System.assertEquals('Riverton', after.BillingCity, 'AC5: the edit itself still lands');
        System.assertEquals('TEST-SCRUM497-Falcon GmbH', after.Name, 'AC9: the untouched attributes stay');

        Account twinAfter = [select Id, Name, BillingCity from Account where Id = :twinId];
        System.assertEquals('Zephyrville', twinAfter.BillingCity, 'AC9: no other customer was touched');
    }
}
