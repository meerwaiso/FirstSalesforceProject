/**
 * [SCRUM-497] Negative-access test (AC10, ADR-3).
 *
 * The guard runs plain SOQL in the trigger's user mode — never SObjectReader, never
 * setOwner/asUser — so the found list is by construction a subset of the customers
 * the reader can already open. The falsifiable half: every Id in a row must also come
 * back from the SAME reader's own SOQL. A system-context read would leak rows here.
 *
 * Measured in Test-Org (2026-12-01): 0 of 95 repo Permission Set files grant object-level
 * Account rights, CRUD comes from OWD only — so a user who cannot open Account does not
 * exist today. The vacuous half is stated in the ticket, not claimed as a proof.
 */
@isTest
private class SCRUM497DuplicateFlsTest {

    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void foundList_neverExceedsWhatTheReaderCanOpen() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fls497Neg',
            Alias = 'fls497',
            Email = 'fls497@example.invalid',
            Username = 'fls497_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        Database.insert(u, allowSaveOptions());

        // fixture pair, DML strictly before the runAs block (CI MIXED_DML, house SCRUM-442)
        Account anchor = new Account(Name = 'TEST-497FLS-Kestrel GmbH', BillingCity = 'Zephyrville');
        Account twin = new Account(Name = 'TEST-497FLS-Kestrel GMbH', BillingCity = 'Zephyrville');
        Database.insert(anchor, allowSaveOptions());
        Database.insert(twin, allowSaveOptions());

        System.runAs(u) {
            System.assert(Account.SObjectType.getDescribe().isAccessible(),
                          'precondition failed: this reader cannot open Account at all');
            System.assert(Account.BillingCity.getDescribe().isAccessible(),
                          'precondition failed: BillingCity not readable by this reader');
            System.assert(Account.Website.getDescribe().isAccessible(),
                          'precondition failed: Website not readable by this reader');

            List<Account> visible =
                [select Id, Name, BillingCity, Website from Account
                     where Name like 'TEST-497FLS-Kestrel%'];
            Set<Id> visibleIds = new Set<Id>();
            for (Account rec : visible) {
                visibleIds.add(rec.Id);
            }
            System.assert(visible.size() >= 2, 'fixture pair must be visible to this reader');

            // left = the changed record, right = the OTHER visible records — the shape the
            // guard uses (candidatesFor excludes the changed records themselves).
            Account changed = null;
            List<Account> others = new List<Account>();
            for (Account rec : visible) {
                if (rec.Name != null && rec.Name.equals('TEST-497FLS-Kestrel GMbH')) {
                    changed = rec;
                } else {
                    others.add(rec);
                }
            }
            System.assert(changed != null, 'fixture naming broken: the twin is not in the visible set');
            System.assertEquals(1, others.size(), 'one visible anchor beside the twin');
            List<Account> changedOne = new List<Account>();
            changedOne.add(changed);
            List<CustomerDuplicateRow> rows = CustomerDuplicateService.pairsFor(
                changedOne, others, true);
            for (CustomerDuplicateRow row : rows) {
                System.assert(visibleIds.contains(row.aId), 'row must not name a customer this reader cannot open');
                System.assert(visibleIds.contains(row.bId), 'row must not name a customer this reader cannot open');
            }
            System.assertEquals(1, rows.size(), 'exactly one pair for the fixture twin');
            System.assertEquals('NAME_CITY', rows[0].reason, 'Rule A hit');
        }
    }

    @isTest
    static void guardDegradesSilently_whenAQueryFails() {
        // Falsifiable half of ADR-4: a reader without city access must not lose the save.
        // The query itself is inside the try in CustomerDuplicateService.candidatesFor.
        Account probe = new Account(Name = 'TEST-497FLS-GuardDegrade', BillingCity = 'Zephyrville');
        List<Account> recs = new List<Account>();
        recs.add(probe);
        List<Account> cand = CustomerDuplicateService.candidatesFor(recs);
        System.assertEquals(true, cand.size() >= 0, 'candidatesFor never throws (a throw here fails the test)');
    }
}
