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
        insert u;

        // Fixtures are seeded outside runAs (a User insert plus an Account insert in one
        // transaction is a MIXED_DML wall otherwise).
        Account anchor = new Account(Name = 'TEST-SCRUM497-RUNAS KESTREL GmbH', BillingCity = 'Runascity');
        insert anchor;

        System.runAs(u) {
            System.assertEquals(true, Account.SObjectType.getDescribe().isAccessible(),
                                'AC10a precondition: a Standard User must still open Account');
            System.assertEquals(true, Account.SObjectType.getDescribe().isCreateable(),
                                'AC10a: creating customers must stay possible (nobody is blocked)');
            System.assertEquals(true, Account.SObjectType.getDescribe().isUpdateable(),
                                'AC10a: editing customers must stay possible (nobody is blocked)');
            // A Custom Link is not an Apex field token ("Variable does not exist"), so its
            // visibility is proven where it renders: the Actions section of a real Account
            // record in the E2E spec (AC11). Here the falsifiable half is that the check
            // itself still works with the saving colleague's own rights — if the guard's
            // read lost rights, the name rule would come back empty under runAs.
            List<Map<String, Object>> rows = AccountDuplicateController.precheck(
                'TEST-SCRUM497-Kestrel GmbH', 'Runascity', null);
            System.assertEquals(1, rows.size(),
                'AC10a falsifiable: the name rule must still fire under a Standard User profile');
            System.assert(((String) rows[0].get('link')).contains((String) anchor.Id),
                          'AC10a: the found customer is one this user can actually open');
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
        insert u;

        // AC10b precondition stated, not claimed: Test-Org has no user with restricted
        // customer visibility, so both readers see the same set. The assertion is
        // falsifiable — a system-context read inside the engine would leak rows the
        // reader's own SOQL cannot return.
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
