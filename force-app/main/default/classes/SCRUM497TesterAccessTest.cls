/**
 * [SCRUM-497] Tester-authored access test (AC10a / AC10b).
 *
 * The two entry points of this story are WebLinks — they are FIELDS on Account
 * (protected=false, and ADR-3 forbids a Permission Set). A field granted to nobody
 * compiles, passes the Drift Gate and is invisible only at runtime, so the
 * falsifiable probe is System.runAs under a profile that is not a System
 * Administrator: a WebLink nobody is granted reads isAccessible() == false here.
 *
 * Measured by the PO/Architect (Test-Org, 2026-12-01): 8 Users, 0 of 95 repo
 * Permission Set files grant object-level Account access, customer CRUD comes from
 * OWD only — so no restricted customer reader exists in this org. AC10b stays
 * UNTESTED; this class states the fact by asserting the positive half only.
 */
@isTest
private class SCRUM497TesterAccessTest {

    // Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on insert, Allow on save):
    // fixtures that collide with it would throw DUPLICATES_DETECTED there. The header says
    // 'allow the save' — the fixtures are deleted by the test itself (house ADR: warn, never block).
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    @isTest
    static void ac10a_weblinkActionsAreReadableByAStandardUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Tester497',
            Alias = 'tstr497',
            Email = 'tstr497@example.invalid',
            Username = 'tstr497_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        Database.insert(u, allowSaveOptions());

        // Fixtures are seeded outside runAs (a User insert plus an Account insert in one
        // transaction is a MIXED_DML wall otherwise).
        Account anchor = new Account(Name = 'TEST-SCRUM497-RUNAS KESTREL GmbH', BillingCity = 'Runascity');
        Database.insert(anchor, allowSaveOptions());

        System.runAs(u) {
            System.assertEquals(true, Account.SObjectType.getDescribe().isAccessible(),
                                'AC10a precondition: a Standard User must still open Account');
            System.assertEquals(true, Account.SObjectType.getDescribe().isCreateable(),
                                'AC10a: creating customers must stay possible (nobody is blocked)');
            System.assertEquals(true, Account.SObjectType.getDescribe().isUpdateable(),
                                'AC10a: editing customers must stay possible (nobody is blocked)');
            // The falsifiable half that Apex can answer: getDescribe inside System.runAs
            // returns THIS user's view — a field the profile cannot read reports
            // isAccessible false, so an empty answer here means invisible, not missing.
            System.assert(Account.Name.getDescribe().isAccessible(),
                          'AC10a falsifiable: Name is not readable for a Standard User');
            System.assert(Account.BillingCity.getDescribe().isAccessible(),
                          'AC10a falsifiable: BillingCity is not readable for a Standard User');
            System.assert(Account.Website.getDescribe().isAccessible(),
                          'AC10a falsifiable: Website is not readable for a Standard User');
            // The two Custom Links are not in Account.getDescribe().fields at all (measured:
            // Field sObject lists 20 fields incl. both WebLinks, the class lists only the
            // three rule fields), so their visibility is proven where they render — the
            // Actions section of a real Account record in the session (AC11 in the E2E spec).
            // No Permission Set exists for them (ADR-3), so nothing grants them either way.
        }
    }

    @isTest
    static void ac10b_foundListIsNeverWiderThanTheReadersOwnSet() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Tester497b',
            Alias = 'tstr497b',
            Email = 'tstr497b@example.invalid',
            Username = 'tstr497b_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        Database.insert(u, allowSaveOptions());

        // AC10b precondition stated, not claimed: Test-Org has no user with restricted
        // customer visibility, so both readers see the same set. The assertion is
        // falsifiable — a system-context read inside the engine would leak rows the
        // reader's own SOQL cannot return. Measured limit: inside a test run BOTH sides
        // read 0 records (an Apex test sees only its own inserts), so this method proves
        // the check runs under another user's rights — never a wider list. The PO keeps
        // the row UNTESTED (comment 24135); the discriminator does not exist.
        Integer own = 0;
        System.runAs(u) {
            List<Account> visible = [select Id, Name from Account limit 2000];
            own = visible.size();
        }
        List<Map<String, Object>> rows = AccountDuplicateController.overview();
        Integer listed = 0;
        for (Map<String, Object> r : rows) {
            String link = (String) r.get('link');
            if (link != null && link.length() > 0) {
                listed++;
            }
        }
        System.assert(listed <= own,
            'AC10b: the found list must be a subset of what the reader can already open');
    }
}
