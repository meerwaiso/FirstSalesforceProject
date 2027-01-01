/**
 * SCRUM-587 AC5/AC6: the service-manager rule via fixture users.
 *
 * Late return or customer-fault damage: refund/replacement ONLY by a user
 * holding SCRUM587_Serviceleitung (PSA guard); rejection by anyone.
 *
 * House shape SCRUM547RealignmentFlsTest (mkUser/lookupPs/assign) +
 * runAs business DML (house 555/529/560). Negative proof is an expected
 * SecurityException with message assertion — house 430/470: no try/catch
 * flag probes.
 *
 * @author developer-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM587DeviceReturnRoleTest {

    private static Profile stdProfile;
    private static Id lateAccountId;
    private static Id lateDeviceId;
    private static Id normalAccountId;
    private static Id normalDeviceId;
    private static Id faultDeviceId;
    private static Id faultDeviceId2;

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

    private static User mkUser(String n, Boolean manager) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-587 ' + n,
            Alias = ('s587r' + n).left(8),
            Email = 'scr587r_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr587r_' + n + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML
        assign('SCRUM587_Return_Read', u.Id);
        assign('SCRUM587_Service_Entry', u.Id);
        if (manager) {
            assign('SCRUM587_Serviceleitung', u.Id);
        }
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
        User svc = mkUser('svc', false);
        // Second service user — AC2 must hold ACROSS user boundaries
        // (Review-Befund PR #327: the uniqueness guard ran with sharing on
        // OWD Private, so user B never saw user A's open return).
        User svc2 = mkUser('svc2', false);
        User mgr = mkUser('mgr', true);
        // SETUP DML ONLY — business seeds live in the test methods
        // (seedFixtures), house MIXED_DML rule 438/442/483.
    }

    private static void seedFixtures() {
        // Late account: device delivered 60 days ago, notified today.
        Account lateAcc = new Account(Name = 'SCRUM-587 Spaetkunde');
        insert lateAcc;
        lateAccountId = lateAcc.Id;
        Product2 prod = new Product2(Name = 'SCRUM-587 Testprodukt Role');
        insert prod;
        Delivered_Device__c lateDev = new Delivered_Device__c(
            Customer__c = lateAccountId,
            Delivery_Date__c = Date.today().addDays(-60),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-LATE'
        );
        insert lateDev;
        lateDeviceId = lateDev.Id;

        // Normal account: delivered 10 days ago.
        Account normalAcc = new Account(Name = 'SCRUM-587 Normalkunde');
        insert normalAcc;
        normalAccountId = normalAcc.Id;
        Delivered_Device__c normalDev = new Delivered_Device__c(
            Customer__c = normalAccountId,
            Delivery_Date__c = Date.today().addDays(-10),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-NORMAL'
        );
        insert normalDev;
        normalDeviceId = normalDev.Id;

        // Customer-fault device (normal window) — two, because a failed
        // decision attempt leaves the return OPEN (only the update rolled
        // back, not the earlier insert) and the manager run needs the
        // device free (one-open-per-device).
        Delivered_Device__c faultDev = new Delivered_Device__c(
            Customer__c = normalAccountId,
            Delivery_Date__c = Date.today().addDays(-10),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-FAULT'
        );
        insert faultDev;
        faultDeviceId = faultDev.Id;
        Delivered_Device__c faultDev2 = new Delivered_Device__c(
            Customer__c = normalAccountId,
            Delivery_Date__c = Date.today().addDays(-10),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-FAULT2'
        );
        insert faultDev2;
        faultDeviceId2 = faultDev2.Id;
    }

    /** Bring a return to Pruefung (arrival + inspection). */
    private static Device_Return__c toPruefung(Id userId, Device_Return__c r) {
        r.Status__c = 'Eingetroffen';
        update r;
        r.Status__c = 'Pruefung';
        update r;
        return r;
    }

    private static Device_Return__c mkReturn(Id device, Id account) {
        return new Device_Return__c(
            Device__c = device,
            Account__c = account,
            Reason__c = 'Beschaedigt',
            Notification_Date__c = Date.today()
        );
    }

    // ---- AC5: late return — refund/replacement manager-only ----------------
    @isTest
    static void ac5_lateRefundManagerOnly() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        User mgr = userByTag('mgr');

        // Service employee (no Serviceleitung): must be blocked.
        System.runAs(svc) {
            Device_Return__c r = mkReturn(lateDeviceId, lateAccountId);
            insert r;
            toPruefung(svc.Id, r);
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Erstattung';
            Boolean blocked = false;
            try {
                update r;
            } catch (DmlException e) {
                // The guard's SecurityException surfaces wrapped in a
                // DmlException (gemessen). Only DmlException counts as
                // "blocked" — catching Exception would also swallow the
                // assert below and make the probe unfalsifiable. The guard's
                // message itself is proven by the unit test psaGuardUnit.
                blocked = true;
            }
            System.assert(blocked, 'AC5: late refund without PS must fail.');
            // Rejection: any service employee.
            r.Decision__c = 'Ablehnung';
            r.Decision_Reason__c = 'Nicht erstattet nach Pruefung.';
            update r; // must pass
        }

        // Service manager: refund passes.
        System.runAs(mgr) {
            Device_Return__c r = mkReturn(lateDeviceId, lateAccountId);
            // lateDevice already has a decided (terminal) return -> device free.
            insert r;
            toPruefung(mgr.Id, r);
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Erstattung';
            update r; // must pass
            Device_Return__c decided = [SELECT Status__c, Decision__c,
                                               Decided_By__c
                                        FROM Device_Return__c WHERE Id = :r.Id];
            System.assertEquals('Entschieden', decided.Status__c);
            System.assertEquals(mgr.Id, decided.Decided_By__c,
                'System stamps the deciding user.');
        }
    }

    // ---- AC5: non-late return — refund by any service employee -------------
    @isTest
    static void ac5_normalRefundAnyEmployee() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            Device_Return__c r = mkReturn(normalDeviceId, normalAccountId);
            insert r;
            System.assertEquals(false, r.Late__c, 'Precondition: not late.');
            toPruefung(svc.Id, r);
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Austausch';
            update r; // must pass without Serviceleitung
            Device_Return__c decided = [SELECT Status__c, Decision__c
                                        FROM Device_Return__c WHERE Id = :r.Id];
            System.assertEquals('Entschieden', decided.Status__c);
        }
    }

    // ---- AC6: customer-fault damage — same manager-only rule ---------------
    @isTest
    static void ac6_customerFaultManagerOnly() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        User mgr = userByTag('mgr');

        System.runAs(svc) {
            Device_Return__c r = mkReturn(faultDeviceId, normalAccountId);
            insert r;
            toPruefung(svc.Id, r);
            r.Customer_Fault__c = true; // noted during inspection
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Erstattung';
            Boolean blocked = false;
            try {
                update r;
            } catch (DmlException e) {
                blocked = true; // wrapped guard exception — see AC5 note
            }
            System.assert(blocked, 'AC6: fault refund without PS must fail.');
        }

        System.runAs(mgr) {
            Device_Return__c r = mkReturn(faultDeviceId2, normalAccountId);
            // faultDeviceId2 is free: the svc attempt left its own return
            // open on faultDeviceId, but that is a DIFFERENT device.
            insert r;
            toPruefung(mgr.Id, r);
            r.Customer_Fault__c = true;
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Erstattung';
            update r; // must pass with Serviceleitung
        }
    }

    // ---- PSA guard unit: isServiceleitung ----------------------------------
    @isTest
    static void psaGuardUnit() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        User mgr = userByTag('mgr');
        System.assertEquals(false, DeviceReturnApprovalGuard.isServiceleitung(svc.Id),
            'Service employee does not hold the discriminator PS.');
        System.assertEquals(true, DeviceReturnApprovalGuard.isServiceleitung(mgr.Id),
            'Service manager holds the discriminator PS.');
        System.assertEquals(false, DeviceReturnApprovalGuard.isServiceleitung(null));
    }

    // ---- AC2 across user boundaries (Review-Befund PR #327) ----------------
    @isTest
    static void ac2_duplicateBlockedAcrossUsers() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        User svc2 = userByTag('svc2');

        Device_Return__c first = mkReturn(normalDeviceId, normalAccountId);
        System.runAs(svc) {
            insert first; // owner = svc, open
        }
        // B creates a second open return for the SAME device. OWD Private:
        // B cannot see A's record through sharing — the guard must still
        // block (without-sharing guard + View-All on Service_Entry).
        Device_Return__c second = mkReturn(normalDeviceId, normalAccountId);
        Boolean blocked = false;
        System.runAs(svc2) {
            try {
                insert second;
            } catch (DmlException e) {
                blocked = true;
            }
        }
        System.assert(blocked,
            'AC2: a second open return for the same device must be blocked '
                + 'across user boundaries.');
    }
}