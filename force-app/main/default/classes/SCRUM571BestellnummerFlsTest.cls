/**
 * [SCRUM-571] FLS negative + positive proof for the three order-number fields.
 *
 * House shape verbatim: SCRUM396BetreuungsstufeFlsTest.cls —
 *   1. temp user on the „Standard User" profile (en_US / America/Los_Angeles;
 *      de_DE and UTC are rejected in this org, verified SCRUM-382)
 *   2. PRECONDITION: object access on Account and Opportunity, otherwise the
 *      FLS assertions below would pass for the wrong reason
 *   3. NEGATIVE without PS: not readable, not writable
 *   4. assign PS SCRUM571_Bestellnummer (System context — a User cannot grant
 *      himself a Permission Set; house SCRUM-442 Cause E: no setup/non-setup
 *      DML entanglement, setup DML first)
 *   5. POSITIVE with PS: readable; Bestellnummer_Kunde__c and
 *      Bestellnummer_Pflicht__c writable; Bestellnummer_Status__c NOT writable
 *      (formula + editable=false)
 *
 * FLS-STATEMENT (measured, not assumed — SCRUM-421 vs SCRUM-430 measured
 * OPPOSITE profile defaults): whether the Standard-User profile auto-granted
 * Read+Edit on the freshly deployed fields is measured AFTER the deploy via
 * scripts/fls-check.sh. A Permission Set can only GRANT, never revoke: if the
 * profile already grants a field, the negative block goes red and that is an
 * Org/profile finding, NOT a code bug.
 *
 * Negative probe is falsifiable (design §6.2): the describe flags are checked
 * directly under runAs — no try/catch around any assertion.
 *
 * @author developer-agent
 * @date 2026-12-30
 */
@isTest
private class SCRUM571BestellnummerFlsTest {

    @isTest
    static void bestellnummerFields_invisibleWithoutPS_readEditWithPS() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];

        User u = new User(
            ProfileId = p.Id,
            LastName = 'Fls571Neg',
            Alias = 'fls571',
            Email = 'fls571neg@example.invalid',
            Username = 'fls571neg_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;

        // 2. Precondition: Standard User has object access on both objects.
        System.runAs(u) {
            System.assert(
                Account.SObjectType.getDescribe().isAccessible(),
                'Precondition failed: Standard User has no Account object access — ' +
                    'the FLS assertions below would pass for the wrong reason.'
            );
            System.assert(
                Opportunity.SObjectType.getDescribe().isAccessible(),
                'Precondition failed: Standard User has no Opportunity object access — ' +
                    'the FLS assertions below would pass for the wrong reason.'
            );
        }

        // 3. NEGATIVE: no Permission Set -> all three fields are invisible.
        System.runAs(u) {
            System.assertEquals(
                false, Account.Bestellnummer_Pflicht__c.getDescribe().isAccessible(),
                'Without PS SCRUM571_Bestellnummer the account flag must NOT be readable'
            );
            System.assertEquals(
                false, Account.Bestellnummer_Pflicht__c.getDescribe().isUpdateable(),
                'Without PS SCRUM571_Bestellnummer the account flag must NOT be writable'
            );
            System.assertEquals(
                false, Opportunity.Bestellnummer_Kunde__c.getDescribe().isAccessible(),
                'Without PS SCRUM571_Bestellnummer the order number must NOT be readable'
            );
            System.assertEquals(
                false, Opportunity.Bestellnummer_Kunde__c.getDescribe().isUpdateable(),
                'Without PS SCRUM571_Bestellnummer the order number must NOT be writable'
            );
            System.assertEquals(
                false, Opportunity.Bestellnummer_Status__c.getDescribe().isAccessible(),
                'Without PS SCRUM571_Bestellnummer the status field must NOT be readable'
            );
        }

        // 4. Grant the Permission Set (System context, own DML step).
        PermissionSet ps = [
            SELECT Id FROM PermissionSet WHERE Name = 'SCRUM571_Bestellnummer' LIMIT 1
        ];
        System.assert(ps != null, 'precondition: Permission Set SCRUM571_Bestellnummer is deployed');
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);

        // 5. POSITIVE: with Permission Set -> readable, edit rights as designed.
        System.runAs(u) {
            System.assertEquals(
                true, Account.Bestellnummer_Pflicht__c.getDescribe().isAccessible(),
                'With PS SCRUM571_Bestellnummer the account flag must be readable'
            );
            System.assertEquals(
                true, Account.Bestellnummer_Pflicht__c.getDescribe().isUpdateable(),
                'With PS SCRUM571_Bestellnummer the account flag must be writable'
            );
            System.assertEquals(
                true, Opportunity.Bestellnummer_Kunde__c.getDescribe().isAccessible(),
                'With PS SCRUM571_Bestellnummer the order number must be readable'
            );
            System.assertEquals(
                true, Opportunity.Bestellnummer_Kunde__c.getDescribe().isUpdateable(),
                'With PS SCRUM571_Bestellnummer the order number must be writable'
            );
            System.assertEquals(
                true, Opportunity.Bestellnummer_Status__c.getDescribe().isAccessible(),
                'With PS SCRUM571_Bestellnummer the status field must be readable'
            );
            // Read-only Formula + PS editable=false: even with the PS it is never writable.
            System.assertEquals(
                false, Opportunity.Bestellnummer_Status__c.getDescribe().isUpdateable(),
                'With PS SCRUM571_Bestellnummer the status field must remain read-only'
            );
        }
    }
}
