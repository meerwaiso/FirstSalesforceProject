/**
 * [SCRUM-531] T1/AC8: FLS negative + positive proof for the five consent
 * fields on Contact and for the MarketingConsentLog__c object.
 *
 * Pattern 1:1 from SCRUM359NewsletterConsentFlsTest: temp user on the
 * Standard User profile (custom fields are invisible to it by default —
 * that is what makes the negative asserts meaningful; System Administrators
 * inherit FLS on custom fields and would pass for the wrong reason), and
 * System.runAs() exercises REAL field-level security. Asserts target the
 * Describe flags, not try/catch SELECTs (design T1). Everything created here
 * rolls back with the test transaction.
 *
 * Field access goes through DIRECT field tokens (Contact.X.getDescribe()),
 * never through a fields-map lookup — the 359 house pattern, no dynamic API.
 *
 * Note (house finding SCRUM-505): the trigger's log DML runs in the acting
 * user's FLS mode — that is why the Write PS carry create/edit and the System
 * PS create-only on the log object, both with field FLS incl. Contact__c;
 * the positive asserts below prove it.
 */
@isTest
private class SCRUM531MarketingConsentFlsTest {

    private static User standardUser(String last, String aliasPrefix) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = last,
            Alias = aliasPrefix,
            Email = (aliasPrefix + '_' + DateTime.now().getTime()) + '@example.invalid',
            Username = (aliasPrefix + '_' + DateTime.now().getTime()) + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE fails in this org (verified in SCRUM-359)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here (verified in SCRUM-359)
        );
        insert u;
        return u;
    }

    private static void grantPS(String psName, Id userId) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = ps.Id);
    }

    /** NEGATIVE: without any PS the five fields are invisible and the log
     *  object is not accessible. */
    @isTest
    static void fieldsInvisibleWithoutPS() {
        User u = standardUser('Fls531Neg', 'fn51');
        System.runAs(u) {
            System.assertEquals(true, Contact.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard User has Contact object access — otherwise the '
                + 'FLS assertions below would pass for the wrong reason');
            System.assertEquals(false, Contact.MarketingConsentStatus__c.getDescribe().isAccessible(),
                'MarketingConsentStatus__c must NOT be readable without a PS');
            System.assertEquals(false, Contact.MarketingConsentStatus__c.getDescribe().isUpdateable(),
                'MarketingConsentStatus__c must NOT be writable without a PS');
            System.assertEquals(false, Contact.MarketingConsentDate__c.getDescribe().isAccessible(),
                'MarketingConsentDate__c must NOT be readable without a PS');
            System.assertEquals(false, Contact.MarketingConsentDate__c.getDescribe().isUpdateable(),
                'MarketingConsentDate__c must NOT be writable without a PS');
            System.assertEquals(false, Contact.MarketingConsentSource__c.getDescribe().isAccessible(),
                'MarketingConsentSource__c must NOT be readable without a PS');
            System.assertEquals(false, Contact.MarketingConsentSource__c.getDescribe().isUpdateable(),
                'MarketingConsentSource__c must NOT be writable without a PS');
            System.assertEquals(false, Contact.MarketingConsentExpiresOn__c.getDescribe().isAccessible(),
                'MarketingConsentExpiresOn__c must NOT be readable without a PS');
            System.assertEquals(false, Contact.MarketingConsent_Expiring_30D__c.getDescribe().isAccessible(),
                'MarketingConsent_Expiring_30D__c must NOT be readable without a PS');
            System.assertEquals(false, MarketingConsentLog__c.SObjectType.getDescribe().isAccessible(),
                'MarketingConsentLog__c must NOT be accessible without a PS');
        }
    }

    /** POSITIVE Read (sales reps, AC8): all five fields readable, none
     *  updatable — formula fields are never updatable. */
    @isTest
    static void readPS_readableButNeverUpdatable() {
        User u = standardUser('Fls531Read', 'fr51');
        grantPS('SCRUM531_MarketingConsent_Read', u.Id);
        System.runAs(u) {
            System.assertEquals(true, Contact.MarketingConsentStatus__c.getDescribe().isAccessible(),
                'status must be readable with the Read PS');
            System.assertEquals(false, Contact.MarketingConsentStatus__c.getDescribe().isUpdateable(),
                'status must NOT be updatable with the Read PS (AC8: sales view only)');
            System.assertEquals(true, Contact.MarketingConsentDate__c.getDescribe().isAccessible(),
                'date must be readable with the Read PS');
            System.assertEquals(false, Contact.MarketingConsentDate__c.getDescribe().isUpdateable(),
                'date must NOT be updatable with the Read PS');
            System.assertEquals(true, Contact.MarketingConsentSource__c.getDescribe().isAccessible(),
                'source must be readable with the Read PS');
            System.assertEquals(false, Contact.MarketingConsentSource__c.getDescribe().isUpdateable(),
                'source must NOT be updatable with the Read PS');
            System.assertEquals(true, Contact.MarketingConsentExpiresOn__c.getDescribe().isAccessible(),
                'expiry formula must be readable with the Read PS');
            System.assertEquals(false, Contact.MarketingConsentExpiresOn__c.getDescribe().isUpdateable(),
                'expiry formula must NOT be updatable');
            System.assertEquals(true, Contact.MarketingConsent_Expiring_30D__c.getDescribe().isAccessible(),
                'gate formula must be readable with the Read PS');
            System.assertEquals(false, Contact.MarketingConsent_Expiring_30D__c.getDescribe().isUpdateable(),
                'gate formula must NOT be updatable');
        }
    }

    /** POSITIVE Write (marketing, AC8): status/date/source updatable; both
     *  formula fields read-only; log object accessible + createable and its
     *  fields incl. Contact__c updatable (trigger DML, SCRUM-505). */
    @isTest
    static void writePS_statusDateSourceUpdatable_logWritable() {
        User u = standardUser('Fls531Write', 'fw51');
        grantPS('SCRUM531_MarketingConsent_Write', u.Id);
        System.runAs(u) {
            System.assertEquals(true, Contact.MarketingConsentStatus__c.getDescribe().isUpdateable(),
                'status must be updatable with the Write PS');
            System.assertEquals(true, Contact.MarketingConsentDate__c.getDescribe().isUpdateable(),
                'date must be updatable with the Write PS');
            System.assertEquals(true, Contact.MarketingConsentSource__c.getDescribe().isUpdateable(),
                'source must be updatable with the Write PS');
            System.assertEquals(true, Contact.MarketingConsentExpiresOn__c.getDescribe().isAccessible(),
                'expiry formula must be readable with the Write PS');
            System.assertEquals(false, Contact.MarketingConsentExpiresOn__c.getDescribe().isUpdateable(),
                'formula field is never updatable');
            System.assertEquals(false, Contact.MarketingConsent_Expiring_30D__c.getDescribe().isUpdateable(),
                'gate formula is never updatable');
            System.assertEquals(true, MarketingConsentLog__c.SObjectType.getDescribe().isAccessible(),
                'log object must be accessible with the Write PS');
            System.assertEquals(true, MarketingConsentLog__c.SObjectType.getDescribe().isCreateable(),
                'log object must be createable with the Write PS (trigger DML)');
            System.assertEquals(true, MarketingConsentLog__c.Contact__c.getDescribe().isUpdateable(),
                'Contact__c must be updatable with the Write PS (trigger sets it)');
            System.assertEquals(true, MarketingConsentLog__c.Old_Status__c.getDescribe().isUpdateable(),
                'Old_Status__c must be updatable with the Write PS');
            System.assertEquals(true, MarketingConsentLog__c.New_Status__c.getDescribe().isUpdateable(),
                'New_Status__c must be updatable with the Write PS');
            System.assertEquals(true, MarketingConsentLog__c.Change_Type__c.getDescribe().isUpdateable(),
                'Change_Type__c must be updatable with the Write PS');
        }
    }

    /** POSITIVE System (batch runner): status updatable, log object and its
     *  fields CREATEABLE — the design gives the System PS objectPermissions
     *  create only (the trigger INSERTs the log rows, nothing updates them),
     *  so the field asserts target isCreateable, not isUpdateable; date/source
     *  stay non-updatable (a PS can only grant, never widen beyond what it names). */
    @isTest
    static void systemPS_statusAndLogWritable_dateSourceNot() {
        User u = standardUser('Fls531Sys', 'fs51');
        grantPS('SCRUM531_MarketingConsent_System', u.Id);
        System.runAs(u) {
            System.assertEquals(true, Contact.MarketingConsentStatus__c.getDescribe().isUpdateable(),
                'status must be updatable with the System PS (batch DML)');
            System.assertEquals(true, MarketingConsentLog__c.SObjectType.getDescribe().isCreateable(),
                'log object must be createable with the System PS');
            System.assertEquals(true, MarketingConsentLog__c.Contact__c.getDescribe().isCreateable(),
                'Contact__c must be settable on create with the System PS (trigger INSERTs the log row)');
            System.assertEquals(true, MarketingConsentLog__c.Old_Status__c.getDescribe().isCreateable(),
                'Old_Status__c must be settable on create with the System PS');
            System.assertEquals(true, MarketingConsentLog__c.New_Status__c.getDescribe().isCreateable(),
                'New_Status__c must be settable on create with the System PS');
            System.assertEquals(true, MarketingConsentLog__c.Change_Type__c.getDescribe().isCreateable(),
                'Change_Type__c must be settable on create with the System PS');
            System.assertEquals(false, Contact.MarketingConsentDate__c.getDescribe().isUpdateable(),
                'date is NOT in the System PS — batch never writes it');
        }
    }
}
