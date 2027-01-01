/**
 * SCRUM-587 AC10/AC11: the sales read view and the negative access proof.
 *
 * House shape SCRUM547RealignmentFlsTest:
 *   - Negatives via getDescribe().isAccessible()/isUpdateable() READS
 *     INSIDE System.runAs, asserted OUTSIDE any try. No try/catch SELECT
 *     or DML-write probes (house 430/470/515).
 *   - Record-level visibility IS probed with plain SOQL inside runAs:
 *     sharing is enforced there even though field FLS is not (house 547).
 *   - PRECONDITION: Standard-User profile grants nothing on the new
 *     object (house 547 F3) — access exists only via the 587 PSen; row
 *     access for sales via the Apex read-shares (OWD Private, ADR-7).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM587DeviceReturnFlsTest {

    private static Profile stdProfile;
    private static Id ownAccountId;
    private static Id foreignAccountId;
    private static Id ownDeviceId;
    private static Id foreignDeviceId;

    private static void baseSetup() {
        stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    }

    /** Fixture user by tag — @TestSetup statics do NOT survive into the
     *  test method (measured 2027-01-01), so re-query by LastName. */
    private static User userByTag(String tag) {
        String ln = 'SCRUM-587 ' + tag;
        List<User> found = [SELECT Id FROM User WHERE LastName = :ln LIMIT 1];
        System.assert(!found.isEmpty(), 'fixture user missing: ' + ln);
        return found[0];
    }

    private static User mkUser(String n) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-587 ' + n,
            Alias = ('s587s' + n).left(8),
            Email = 'scr587s_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr587s_' + n + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML
        return u;
    }

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(!found.isEmpty(),
            'precondition: Permission Set ' + psName + ' is deployed in Test-Org');
        return found[0].Id;
    }

    private static void assign(String psName, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId, PermissionSetId = lookupPs(psName)); // setup DML
    }

    @TestSetup
    static void makeData() {
        baseSetup();
        User svc = mkUser('svc');
        assign('SCRUM587_Return_Read', svc.Id);
        assign('SCRUM587_Service_Entry', svc.Id);

        User sales = mkUser('sales');
        assign('SCRUM587_Return_Read', sales.Id);
        assign('SCRUM587_Vertrieb_Read', sales.Id);

        User none = mkUser('none'); // KEIN 587-PS — Negativ-Fall
        // SETUP DML ONLY — business seeds + the two returns live in the
        // test methods (seedFixtures), house MIXED_DML rule 438/442/483.
    }

    private static void seedFixtures() {
        // Own account: owned BY the sales user (O-3). Foreign account:
        // owned by the running user — the sales user must see nothing.
        Account own = new Account(Name = 'SCRUM-587 Vertriebskunde', OwnerId = userByTag('sales').Id);
        insert own;
        ownAccountId = own.Id;
        Account foreign = new Account(Name = 'SCRUM-587 Fremdkunde');
        insert foreign;
        foreignAccountId = foreign.Id;

        Product2 prod = new Product2(Name = 'SCRUM-587 Testprodukt FLS');
        insert prod;

        Delivered_Device__c dOwn = new Delivered_Device__c(
            Customer__c = ownAccountId,
            Delivery_Date__c = Date.today().addDays(-5),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-SALES-OWN');
        insert dOwn;
        ownDeviceId = dOwn.Id;

        Delivered_Device__c dForeign = new Delivered_Device__c(
            Customer__c = foreignAccountId,
            Delivery_Date__c = Date.today().addDays(-5),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-SALES-FOREIGN');
        insert dForeign;
        foreignDeviceId = dForeign.Id;

        User svcRec = userByTag('svc');
        System.runAs(svcRec) {
            insert new Device_Return__c(
                Device__c = ownDeviceId, Account__c = ownAccountId,
                Reason__c = 'Falsches_Modell', Notification_Date__c = Date.today());
            insert new Device_Return__c(
                Device__c = foreignDeviceId, Account__c = foreignAccountId,
                Reason__c = 'Beschaedigt', Notification_Date__c = Date.today());
        }
    }

    // ---- AC10: sales sees own-account returns, read-only -------------------
    @isTest
    static void ac10_salesSeesOwnAccountReturnsReadOnly() {
        seedFixtures(); // business seeds — see makeData comment
        User sales = userByTag('sales');
        Integer ownRows;
        Boolean objectAccessible;
        Boolean lateReadable;
        Boolean decisionUpdatable;
        System.runAs(sales) {
            ownRows = [SELECT COUNT() FROM Device_Return__c
                       WHERE Account__c = :ownAccountId];
            objectAccessible =
                Device_Return__c.getSObjectType().getDescribe().isAccessible();
            lateReadable = Device_Return__c.Late__c.getDescribe().isAccessible();
            decisionUpdatable =
                Device_Return__c.Decision__c.getDescribe().isUpdateable();
        }
        System.assertEquals(1, ownRows,
            'AC10: read-share on the account owner makes the return visible.');
        System.assertEquals(true, objectAccessible,
            'AC10: the read PS grants object access.');
        System.assertEquals(true, lateReadable,
            'AC10: formula fields are readable under the read PS.');
        System.assertEquals(false, decisionUpdatable,
            'AC10: sales have NO edit on any field (Vertrieb_Read).');
    }

    // ---- AC10/negative: foreign account stays invisible --------------------
    @isTest
    static void ac10_salesOfOtherAccountSeesNothing() {
        seedFixtures(); // business seeds — see makeData comment
        User sales = userByTag('sales');
        Integer foreignRows;
        System.runAs(sales) {
            foreignRows = [SELECT COUNT() FROM Device_Return__c
                           WHERE Account__c = :foreignAccountId];
        }
        System.assertEquals(0, foreignRows,
            'AC10: OWD Private + no share -> a foreign account\'s return '
                + 'is invisible (the row exists, sharing hides it).');
    }

    // ---- Negative: without any PS the object is inaccessible ---------------
    @isTest
    static void negative_noPsInaccessible() {
        seedFixtures(); // business seeds — see makeData comment
        User none = userByTag('none');
        Boolean objectAccessible;
        Boolean statusReadable;
        System.runAs(none) {
            objectAccessible =
                Device_Return__c.getSObjectType().getDescribe().isAccessible();
            statusReadable =
                Device_Return__c.Status__c.getDescribe().isAccessible();
        }
        System.assertEquals(false, objectAccessible,
            'Negative: no PS -> object NOT accessible (profile grants nothing).');
        System.assertEquals(false, statusReadable,
            'Negative: no PS -> fields NOT readable.');
    }

    // ---- Service entry can edit, sales cannot (field-level contrast) -------
    @isTest
    static void serviceEntryVsSalesEditContrast() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        User sales = userByTag('sales');
        Boolean svcDecisionUpdatable;
        Boolean salesDecisionUpdatable;
        System.runAs(svc) {
            svcDecisionUpdatable =
                Device_Return__c.Decision__c.getDescribe().isUpdateable();
        }
        System.runAs(sales) {
            salesDecisionUpdatable =
                Device_Return__c.Decision__c.getDescribe().isUpdateable();
        }
        System.assertEquals(true, svcDecisionUpdatable,
            'Service_Entry grants edit on the decision fields (ADR-8).');
        System.assertEquals(false, salesDecisionUpdatable,
            'Vertrieb_Read grants read only.');
    }
}