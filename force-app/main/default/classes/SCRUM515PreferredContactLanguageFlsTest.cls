/**
 * [SCRUM-515] FLS positiv + negativ for Contact.Preferred_Contact_Language__c (AC5).
 *
 * House pattern SCRUM470PreferredContactMethodFlsTest (same object, same Read+Edit PS),
 * with the design's PREZISIERUNG (docs/SCRUM-515-design.md, Test-Anforderungen):
 *   1. temp User on the "Standard User" profile (no FLS on the new field)
 *   2. PRECONDITION first: object-level Contact access, otherwise every FLS assert
 *      below would be green for the WRONG reason (missing Contact CRUD, not FLS)
 *   3. NEGATIVE: without the PS the field is NOT accessible and NOT updateable
 *      — per design ONLY via getDescribe().isAccessible()/isUpdateable() under runAs,
 *      NO try/catch-SELECT probes (house lesson 430/470: they cannot fail reliably)
 *   4. assign PS SCRUM515_PreferredContactLanguage (setup DML strictly FIRST)
 *   5. POSITIVE: with the PS the field is readable AND writable (set, change, read back)
 *
 * New custom fields are FLS-locked per default in this org (SCRUM-382/470 house finding:
 * even System Admins needed the PS), so the negative is meaningful — but it is still a
 * PROBE: if a Profile row granted the field, the negative assert reddens instead of
 * passing by luck. fls-gate.py requires System.runAs in classes touching new fields.
 */
@isTest
private class SCRUM515PreferredContactLanguageFlsTest {

    private static final String PS_NAME = 'SCRUM515_PreferredContactLanguage';

    private static User mkTestUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String sfx = String.valueOf(System.now().getTime());
        User u = new User(
            ProfileId            = p.Id,
            LastName             = 'Fls515',
            Alias                = 'f515' + tag,
            Email                = 'f515' + tag + sfx + '@x.invalid',
            Username             = 'f515' + tag + sfx + '@x.invalid',
            EmailEncodingKey     = 'UTF-8',
            LanguageLocaleKey    = 'en_US',
            LocaleSidKey         = 'en_US',
            TimeZoneSidKey       = 'America/Los_Angeles'
        );
        insert u;
        return u;
    }

    private static Boolean contactReadableBy(final User u) {
        Boolean readable = false;
        System.runAs(u) {
            readable = Contact.SObjectType.getDescribe().isAccessible();
        }
        return readable;
    }

    private static void assignPS(User u) {
        Id psId = [SELECT Id FROM PermissionSet WHERE Name = :PS_NAME LIMIT 1].Id;
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psId);
    }

    // ---- Precondition: Standard User has object-level Contact access -------
    @isTest
    static void precondition_contact_object_access() {
        User u = mkTestUser('pre');
        System.assert(
            contactReadableBy(u),
            'Precondition failed: the Standard User has no object-level Contact access — '
                + 'every FLS assert below would be green for the wrong reason.'
                + ' A test-local object-access PS is needed then (house SCRUM442/451/464/467_TestObjectAccess).'
        );
    }

    // ---- AC5 NEGATIVE: without the PS the field is locked -------------------
    @isTest
    static void withoutPS_field_locked() {
        User u = mkTestUser('neg');
        System.assert(
            contactReadableBy(u),
            'Precondition failed: Standard User has no Contact access — a negative below '
                + 'would come from the missing CRUD, not from the missing FLS.'
        );

        Boolean readable = false;
        Boolean updateable = false;
        System.runAs(u) {
            readable = Contact.Preferred_Contact_Language__c.getDescribe().isAccessible();
            updateable = Contact.Preferred_Contact_Language__c.getDescribe().isUpdateable();
        }
        System.assertEquals(
            false, readable,
            'Without PS SCRUM515_PreferredContactLanguage: Preferred_Contact_Language__c must NOT be accessible (AC5 negative).'
        );
        System.assertEquals(
            false, updateable,
            'Without PS: Preferred_Contact_Language__c must NOT be updateable (AC5 negative).'
        );
    }

    // ---- AC5 POSITIVE: with the PS the field is readable and writable -------
    @isTest
    static void withPS_readable_and_writable() {
        User u = mkTestUser('pos');
        assignPS(u); // setup DML strictly FIRST (MIXED_DML rule, Lücke C)

        Boolean readable = false;
        Boolean updateable = false;
        System.runAs(u) {
            readable = Contact.Preferred_Contact_Language__c.getDescribe().isAccessible();
            updateable = Contact.Preferred_Contact_Language__c.getDescribe().isUpdateable();
        }
        System.assert(readable, 'With PS: Preferred_Contact_Language__c must be accessible (AC5).');
        System.assert(updateable, 'With PS: Preferred_Contact_Language__c must be updateable (AC5).');

        Id contactId;
        System.runAs(u) {
            Contact c = new Contact(LastName = 'TEST-SCRUM-515-FLS-POS', Preferred_Contact_Language__c = 'Deutsch');
            insert c;
            contactId = c.Id;
        }

        String read1;
        System.runAs(u) {
            read1 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :contactId LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('Deutsch', read1, 'With PS: SELECT returns the value that was entered (AC5).');

        System.runAs(u) {
            Contact c2 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :contactId LIMIT 1];
            c2.Preferred_Contact_Language__c = 'Français';
            update c2; // no exception = writable by a PS holder (AC5)
        }

        String read2;
        System.runAs(u) {
            read2 = [SELECT Preferred_Contact_Language__c FROM Contact WHERE Id = :contactId LIMIT 1].Preferred_Contact_Language__c;
        }
        System.assertEquals('Français', read2, 'With PS: the PS holder changed the value (AC5).');
    }
}
