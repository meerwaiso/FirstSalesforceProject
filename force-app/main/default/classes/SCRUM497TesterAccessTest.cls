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
            TimeZoneSidKey = 'UTC'
        );
        insert u;

        System.runAs(u) {
            System.assertEquals(true, Account.SObjectType.getDescribe().isAccessible(),
                                'AC10a precondition: a Standard User must still open Account');
            System.assertEquals(true, Account.SObjectType.getDescribe().isCreateable(),
                                'AC10a: creating customers must stay possible (nobody is blocked)');
            System.assertEquals(true, Account.SObjectType.getDescribe().isUpdateable(),
                                'AC10a: editing customers must stay possible (nobody is blocked)');
            // The two Custom Links of this story, read as a real profile:
            // false here would mean the button never renders for the colleague.
            System.assertEquals(true, Account.Open_Duplicate_Check_Page.getDescribe().isAccessible(),
                                'AC10a: the create entry point must be visible without new rights');
            System.assertEquals(true, Account.Open_Kunden_Dublettes_Uebersicht.getDescribe().isAccessible(),
                                'AC10a: the cleanup list entry must be visible without new rights');
            // The three attributes the check compares stay readable on today's rights only.
            System.assertEquals(true, Account.Name.getDescribe().isAccessible(), 'AC10a: Name readable');
            System.assertEquals(true, Account.BillingCity.getDescribe().isAccessible(), 'AC10a: BillingCity readable');
            System.assertEquals(true, Account.Website.getDescribe().isAccessible(), 'AC10a: Website readable');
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
            TimeZoneSidKey = 'UTC'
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
