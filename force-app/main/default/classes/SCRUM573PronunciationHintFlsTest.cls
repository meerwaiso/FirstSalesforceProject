/**
 * [SCRUM-573] FLS negative + positive proof for Pronunciation_Hint__c.
 *
 * House pattern SCRUM-344/353/359: System.runAs() on the "Standard User"
 * profile exercises REAL field-level security (runAs does not bypass FLS).
 *
 * Design:
 *   1. temp user on the "Standard User" profile (Contact object CRUD by
 *      default, no FLS on the custom field)
 *   2. PRECONDITION: object-level Contact access is present, otherwise the
 *      FLS assertion below would pass for the wrong reason
 *   3. NEGATIVE: without PS -> field not readable, not writable
 *   4. assign PS SCRUM573_PronunciationHint to the temp user
 *   5. POSITIVE: with PS -> field readable AND writable; Contact round-trip
 *      with a value and with an empty value (field is optional, AC: saving
 *      an empty hint throws nothing)
 *
 * Everything created here (user, PermissionSetAssignment) rolls back with
 * the test transaction — the org is left untouched.
 */
@isTest
private class SCRUM573PronunciationHintFlsTest {

    private static Schema.DescribeFieldResult field() {
        return Contact.Pronunciation_Hint__c.getDescribe();
    }

    private static User tempStandardUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fls573Test',
            Alias = 'fls57',
            Email = 'fls573test@example.invalid',
            Username = 'fls573test_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE fails in this org (verified)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here: restricted picklist (verified)
        );
        insert u;
        return u;
    }

    @isTest
    static void hint_notAccessibleWithoutPS_accessibleWithPS() {
        User u = tempStandardUser();

        // 2. Precondition: Standard User has Contact object access.
        System.runAs(u) {
            System.assert(
                Contact.SObjectType.getDescribe().isAccessible(),
                'Precondition failed: Standard User has no Contact object access — ' +
                    'the FLS assertions below would pass for the wrong reason.'
            );
        }

        // 3. NEGATIVE: no Permission Set -> field invisible.
        System.runAs(u) {
            System.assertEquals(
                false, field().isAccessible(),
                'Without PS SCRUM573_PronunciationHint the field must NOT be readable'
            );
            System.assertEquals(
                false, field().isUpdateable(),
                'Without PS SCRUM573_PronunciationHint the field must NOT be writable'
            );
        }

        // 4. Grant the Permission Set.
        PermissionSet ps = [
            SELECT Id FROM PermissionSet WHERE Name = 'SCRUM573_PronunciationHint' LIMIT 1
        ];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);

        // 5. POSITIVE: with Permission Set -> field readable and writable,
        //    round-trip with value and with empty value (optional field).
        System.runAs(u) {
            System.assertEquals(
                true, field().isAccessible(),
                'With PS SCRUM573_PronunciationHint the field must be readable'
            );
            System.assertEquals(
                true, field().isUpdateable(),
                'With PS SCRUM573_PronunciationHint the field must be writable'
            );

            Account a = new Account(Name = 'SCRUM573 Test Account');
            insert a;
            Contact c = new Contact(LastName = 'Siobhan', AccountId = a.Id);
            insert c;

            c.Pronunciation_Hint__c = 'Shi-VAWN';
            update c;
            Contact withHint = [
                SELECT Pronunciation_Hint__c FROM Contact WHERE Id = :c.Id LIMIT 1
            ];
            System.assertEquals('Shi-VAWN', withHint.Pronunciation_Hint__c);

            withHint.Pronunciation_Hint__c = '';
            update withHint;
            Contact emptyHint = [
                SELECT Pronunciation_Hint__c FROM Contact WHERE Id = :c.Id LIMIT 1
            ];
            // cleared text field comes back as null (measured), not ''
            System.assertEquals(null, emptyHint.Pronunciation_Hint__c);
        }
    }
}
