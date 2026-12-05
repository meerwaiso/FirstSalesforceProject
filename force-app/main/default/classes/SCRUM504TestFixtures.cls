/**
 * [SCRUM-504] Shared test helper — house pattern SCRUM-370/432/434/442.
 *
 * Deliberately NOT @isTest (house finding, SCRUM442TestFixtures REMARK, Prod-Org
 * Drift Gate run 36585422149): @isTest made the class test-visible but withheld it
 * from referencing test classes during a Prod-Org check-only validation
 * ("Type is not visible" → red drift gate). As a plain public class it sits in the
 * always-visible layer. Only ever called from @isTest methods — production-neutral.
 * Must be DEPLOYED (Test-Org now, Prod at Release) so the drift gate can compile it.
 *
 * rollupUser(tag): Standard User carrying SCRUM504_LastContact (Read-FLS on the
 * three rollup fields + Is_Inactive__c). User AND PermissionSetAssignment are
 * created in System context BEFORE any business DML (a User cannot grant himself a
 * PSA; Setup-DML outside the runAs avoids MIXED_DML — house SCRUM-442 Cause B).
 * The field-bearing business DML/SOQL of the test then runs inside System.runAs(u).
 *
 * @author developer-agent
 * @date 2026-12-04
 */
public without sharing class SCRUM504TestFixtures {

    // Unique username within one test class run (several methods, one tx each).
    private static Integer n = 0;

    private static final String[] PS_NAMES = new String[] {
        'SCRUM504_LastContact',
        // House finding SCRUM-436/437 (measured 2026-10-11): a trigger WRITE to a
        // field is NOT covered by an editable=false grant — "editable=false and do
        // not cover a trigger write". The handler updates the rollup fields at every
        // activity save, and the fixtures set test values (stale dates, Is_Inactive)
        // in their own DML, so the fixture user carries the Edit variant too.
        // Same shape as SCRUM-442 (Read + Write + System) and SCRUM-449
        // (Read PS + separate Write PS). Released Read scope stays read-only.
        'SCRUM504_LastContact_System'
    };

    /**
     * Creates a Standard User, assigns the SCRUM-504 Permission Set(s) and returns
     * it. Use as the System.runAs target for all DML/SOQL touching the new fields.
     */
    public static User rollupUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(System.now().getTime());
        String t = (tag == null || tag == '') ? 'x' : tag.replace(' ', '').replace('-', '');
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Scr504F',
            Alias = 'scr504',
            Email = 'scr504fix_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            Username = 'scr504fix_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        for (String psName : PS_NAMES) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            if (ps != null) {
                insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
            }
        }
        return u;
    }
}
