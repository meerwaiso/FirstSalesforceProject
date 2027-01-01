/**
 * SCRUM-587 AC1-AC4: recording and the rigid status machine.
 *
 * House shape SCRUM547RealignmentFlsTest (mkUser/lookupPs/assign, negatives
 * via expected DmlException with message assertion — house 430/470: no
 * try/catch flag probes) + runAs business DML (house 555/529/560).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM587DeviceReturnCoreTest {

    private static Profile stdProfile;
    private static Id accountId;
    private static Id deviceId;
    private static Id otherAccountId;
    private static Id otherDeviceId;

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
            Alias = ('s587c' + n).left(8),
            Email = 'scr587c_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr587c_' + n + '_' + stamp + '@example.invalid',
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
        // BEFUND (gemessen 2027-01-01, Probe zzDebug): @TestSetup-Records
        // überleben in die Testmethode, aber STATIC-Variablen NICHT (pro
        // Phase neue Klasseninstanz). Fixture-User werden deshalb in der
        // Methode per LastName neu queried (userByTag), nicht über static.
    }

    private static void seedFixtures() {
        // Business seeds (non-setup DML, system context — the test methods
        // contain NO setup DML, so no mixed transaction).
        Account a = new Account(Name = 'SCRUM-587 Kunde A');
        insert a;
        accountId = a.Id;
        Account a2 = new Account(Name = 'SCRUM-587 Kunde B');
        insert a2;
        otherAccountId = a2.Id;

        // Delivered_Device__c requires Product__c (SCRUM-564 guard).
        Product2 prod = new Product2(Name = 'SCRUM-587 Testprodukt');
        insert prod;

        Delivered_Device__c d = new Delivered_Device__c(
            Customer__c = accountId,
            Delivery_Date__c = Date.today().addDays(-10),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-DEV-A'
        );
        insert d;
        deviceId = d.Id;

        Delivered_Device__c d2 = new Delivered_Device__c(
            Customer__c = otherAccountId,
            Delivery_Date__c = Date.today().addDays(-10),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-DEV-B'
        );
        insert d2;
        otherDeviceId = d2.Id;
    }

    private static Device_Return__c mkReturn(Id device, Id account, Date deliveredOffsetBase) {
        return new Device_Return__c(
            Device__c = device,
            Account__c = account,
            Reason__c = 'Falsches_Modell',
            Notification_Date__c = Date.today()
        );
    }

    // ---- AC1: recording creates the return in status Angekuendigt ---------
    @isTest
    static void ac1_recordDefaultsAndSnapshot() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        Device_Return__c inserted;
        System.runAs(svc) {
            Device_Return__c r = mkReturn(deviceId, accountId, null);
            insert r;
            inserted = [SELECT Id, Status__c, Account__c, Is_Open__c, Late__c
                        FROM Device_Return__c WHERE Id = :r.Id];
        }
        System.assertEquals('Angekuendigt', inserted.Status__c,
            'AC1: a new return starts in Angekuendigt.');
        System.assertEquals(accountId, inserted.Account__c,
            'AC1: Account__c snapshot from Device__r.Customer__c.');
        System.assertEquals(true, inserted.Is_Open__c, 'AC1: open flag set.');
        System.assertEquals(false, inserted.Late__c,
            'AC1: notified 10 days after delivery — not late.');
    }

    // ---- AC2: only devices of this customer; one open return per device ---
    @isTest
    static void ac2_foreignDeviceRejected() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            try {
                // Device of customer B, but account A is set (account context).
                insert mkReturn(otherDeviceId, accountId, null);
                System.assert(false, 'AC2: foreign device must be rejected.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'),
                    'AC2: clear guard message expected, got: ' + e.getMessage());
            }
        }
    }

    @isTest
    static void ac2_secondOpenReturnRejected() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            insert mkReturn(deviceId, accountId, null);
            try {
                insert mkReturn(deviceId, accountId, null);
                System.assert(false, 'AC2: second open return must be rejected.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('offene'),
                    'AC2: clear message expected, got: ' + e.getMessage());
            }
        }
    }

    // ---- AC3: reason "other" needs explanation; rejection needs reason ----
    @isTest
    static void ac3_otherReasonNeedsDetail() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            try {
                Device_Return__c r = mkReturn(deviceId, accountId, null);
                r.Reason__c = 'Sonstiges';
                insert r;
                System.assert(false, 'AC3: Sonstiges without detail must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587')
                    || e.getMessage().contains('Erklärung'),
                    'AC3: validation message expected, got: ' + e.getMessage());
            }
            Device_Return__c ok = mkReturn(deviceId, accountId, null);
            ok.Reason__c = 'Sonstiges';
            ok.Reason_Detail__c = 'Kunde wished a different colour';
            insert ok; // must pass
        }
    }

    @isTest
    static void ac3_rejectionNeedsWrittenReason() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            Device_Return__c r = mkReturn(deviceId, accountId, null);
            insert r;
            r.Status__c = 'Eingetroffen';
            update r;
            r.Status__c = 'Pruefung';
            update r;
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Ablehnung';
            // no Decision_Reason__c -> must fail
            try {
                update r;
                System.assert(false, 'AC3: rejection without reason must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587')
                    || e.getMessage().contains('Ablehnung'),
                    'AC3: validation message expected, got: ' + e.getMessage());
            }
            r.Decision_Reason__c = 'Gerät war nicht defekt.';
            update r; // must pass
            Device_Return__c decided = [SELECT Status__c, Decision__c
                                        FROM Device_Return__c WHERE Id = :r.Id];
            System.assertEquals('Entschieden', decided.Status__c);
            System.assertEquals('Ablehnung', decided.Decision__c);
        }
    }

    // ---- AC3: steps cannot be skipped; cancel only before arrival ---------
    @isTest
    static void ac3_noSkippingSteps() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            Device_Return__c r = mkReturn(deviceId, accountId, null);
            insert r;
            try {
                r.Status__c = 'Pruefung'; // skip Eingetroffen
                update r;
                System.assert(false, 'AC3: skipping steps must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'),
                    'AC3: machine message expected, got: ' + e.getMessage());
            }
            try {
                r.Status__c = 'Entschieden'; // skip two
                update r;
                System.assert(false, 'AC3: skipping to decided must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'));
            }
            // backward step
            r.Status__c = 'Eingetroffen';
            update r;
            try {
                r.Status__c = 'Angekuendigt';
                update r;
                System.assert(false, 'AC3: backward step must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'));
            }
        }
    }

    @isTest
    static void ac3_cancelOnlyBeforeArrival() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            // Cancel from Angekuendigt: allowed.
            Device_Return__c r1 = mkReturn(deviceId, accountId, null);
            insert r1;
            r1.Status__c = 'Storniert';
            update r1;
            Device_Return__c cancelled = [SELECT Status__c FROM Device_Return__c
                                          WHERE Id = :r1.Id];
            System.assertEquals('Storniert', cancelled.Status__c);

            // r1 is terminal now -> deviceId is free again for r3.
            // Arrived return: cancel must fail.
            Device_Return__c r3 = mkReturn(deviceId, accountId, null);
            insert r3;
            r3.Status__c = 'Eingetroffen';
            update r3;
            try {
                r3.Status__c = 'Storniert';
                update r3;
                System.assert(false, 'AC3: cancel after arrival must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'));
            }
        }
    }

    // ---- AC3: a decided return can no longer be changed -------------------
    @isTest
    static void ac3_decidedReturnLocked() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            Device_Return__c r = mkReturn(deviceId, accountId, null);
            insert r;
            r.Status__c = 'Eingetroffen';
            update r;
            r.Status__c = 'Pruefung';
            update r;
            r.Status__c = 'Entschieden';
            r.Decision__c = 'Erstattung'; // not late -> any service employee
            update r;

            try {
                r.Reason_Detail__c = 'attempted change';
                update r;
                System.assert(false, 'AC3: decided return must be locked.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'),
                    'AC3: lock message expected, got: ' + e.getMessage());
            }
            // Storniert is terminal too.
            Device_Return__c r2 = mkReturn(deviceId, accountId, null);
            // deviceId is open again? No — r is Entschieden (terminal, not
            // open per Is_Open__c). Insert must pass.
            insert r2;
            r2.Status__c = 'Storniert';
            update r2;
            try {
                r2.Reason_Detail__c = 'attempted change';
                update r2;
                System.assert(false, 'AC3: cancelled return must be locked.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'));
            }
        }
    }

    // ---- AC1: insert with a non-default status is rejected ----------------
    @isTest
    static void ac1_insertWithAdvancedStatusRejected() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            Device_Return__c r = mkReturn(deviceId, accountId, null);
            r.Status__c = 'Eingetroffen';
            try {
                insert r;
                System.assert(false, 'AC1: insert with advanced status must fail.');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('SCRUM-587'));
            }
        }
    }

    // ---- Arrival stamps the SLA fields ------------------------------------
    @isTest
    static void arrivalSetsDateAndDeadline() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        System.runAs(svc) {
            Device_Return__c r = mkReturn(deviceId, accountId, null);
            insert r;
            r.Status__c = 'Eingetroffen';
            update r;
            Device_Return__c arrived = [SELECT Arrival_Date__c, Deadline_At__c
                                        FROM Device_Return__c WHERE Id = :r.Id];
            System.assertEquals(Date.today(), arrived.Arrival_Date__c,
                'System stamps the arrival date.');
            System.assertNotEquals(null, arrived.Deadline_At__c,
                'System stamps the 5-working-day deadline.');
            System.assertEquals(23, arrived.Deadline_At__c.hour(),
                'Deadline is end of day.');
        }
    }

    // ---- Bulkification: 200 returns in one event ---------------------------
    @isTest
    static void bulk200() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        String prodName = 'SCRUM-587 Testprodukt';
        Id prodId = [SELECT Id FROM Product2 WHERE Name = :prodName LIMIT 1].Id;
        List<Delivered_Device__c> devices = new List<Delivered_Device__c>();
        for (Integer i = 0; i < 200; i++) {
            devices.add(new Delivered_Device__c(
                Customer__c = accountId,
                Delivery_Date__c = Date.today().addDays(-5),
                Product__c = prodId,
                Serial_Number__c = 'S587-BULK-' + i
            ));
        }
        insert devices;
        List<Device_Return__c> returns = new List<Device_Return__c>();
        for (Delivered_Device__c d : devices) {
            returns.add(new Device_Return__c(
                Device__c = d.Id,
                Account__c = accountId,
                Reason__c = 'Passt_Nicht',
                Notification_Date__c = Date.today()
            ));
        }
        System.runAs(svc) {
            Test.startTest();
            insert returns; // one DML statement, one trigger invocation
            Test.stopTest();
        }
        System.assertEquals(200, [SELECT COUNT() FROM Device_Return__c]);
    }
}