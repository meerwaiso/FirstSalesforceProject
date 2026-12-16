/**
 * [SCRUM-531] Trigger tests: audit trail (T2/AC6), re-grant protection
 * (T4/AC5), validation rules (T5/AC2), renewal (AC3).
 *
 * Pattern from SCRUM359NewsletterConsentFlsTest: System.runAs with a
 * Standard User holding the Write permission set, so the trigger's log DML
 * runs under the acting user's REAL FLS (house finding SCRUM-505) and the
 * audit assertions prove the feature for a marketing user, not for admin.
 *
 * Discipline: setup DML (User, PermissionSetAssignment) strictly first, all
 * business DML under runAs, one startTest/stopTest pair per method, fixtures
 * seeded with ONE bulk insert where several records are needed (house bulk
 * rule: separate insert statements = separate trigger invocations).
 * Falsifiable asserts: every refuse-path has a System.assert(false) that
 * turns the test red if the guard stops firing (design T4).
 */
@isTest
private class SCRUM531MarketingConsentTest {

    private static Integer userSeq = 0;

    /** Standard User + one named permission set. SETUP DML only. */
    private static User userWithPS(String psName) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        userSeq++;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Consent531',
            Alias = 'cns51',
            Email = 'consent531_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'consent531_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE fails in this org (verified in SCRUM-359)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here (verified in SCRUM-359)
        );
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        return u;
    }

    /** T2/AC6: every status change writes exactly one row; who = CreatedById. */
    @isTest
    static void auditLog_statusChanges_writeOneRowEach() {
        User w = userWithPS('SCRUM531_MarketingConsent_Write');
        Contact c;
        Test.startTest();
        System.runAs(w) {
            System.assertEquals(true, Contact.SObjectType.getDescribe().isCreateable(),
                'Precondition: Standard User needs Contact create access');
            c = new Contact(LastName = 'Audit531');
            insert c; // picklist default (Keine_Einwilligung) applies; the exemption keeps this insert log-free
            c.MarketingConsentStatus__c = 'Einwilligung_erteilt';
            c.MarketingConsentDate__c = Date.today();
            c.MarketingConsentSource__c = 'Web_Formular';
            update c;
            List<MarketingConsentLog__c> afterFirst =
                [SELECT Old_Status__c, New_Status__c, Change_Type__c, CreatedById
                 FROM MarketingConsentLog__c];
            System.assertEquals(1, afterFirst.size(), 'blank->erteilt: exactly one log row');
            System.assertEquals('Keine_Einwilligung', afterFirst[0].Old_Status__c,
                'first grant: old = the default status the insert carried (never blank after insert)');
            System.assertEquals('Einwilligung_erteilt', afterFirst[0].New_Status__c);
            System.assertEquals('Manuell', afterFirst[0].Change_Type__c);
            System.assertEquals(w.Id, afterFirst[0].CreatedById,
                'AC6 who: CreatedById of the log row is the acting user');
            c.MarketingConsentStatus__c = 'Einwilligung_widerrufen';
            update c;
        }
        Test.stopTest();
        List<MarketingConsentLog__c> all =
            [SELECT Old_Status__c, New_Status__c, Change_Type__c, Contact__c
             FROM MarketingConsentLog__c];
        System.assertEquals(2, all.size(), 'every status change = exactly one row');
        Boolean found = false;
        for (MarketingConsentLog__c l : all) {
            if (l.Old_Status__c == 'Einwilligung_erteilt'
                && l.New_Status__c == 'Einwilligung_widerrufen') {
                found = true;
                System.assertEquals('Manuell', l.Change_Type__c);
                System.assertEquals(c.Id, l.Contact__c);
            }
        }
        System.assert(found, 'erteilt->widerrufen row missing');
    }

    /** T2: blank -> Keine_Einwilligung (go-live backfill) writes NOTHING. */
    @isTest
    static void auditLog_backfillBlankToNone_writesNothing() {
        User w = userWithPS('SCRUM531_MarketingConsent_Write');
        Test.startTest();
        System.runAs(w) {
            Contact c1 = new Contact(LastName = 'Backfill531');
            insert c1;
            c1.MarketingConsentStatus__c = 'Keine_Einwilligung';
            update c1; // exempt: old blank, new Keine_Einwilligung
            Contact c2 = new Contact(LastName = 'Backfill531b',
                MarketingConsentStatus__c = 'Keine_Einwilligung');
            insert c2; // exempt: same shape on insert
        }
        Test.stopTest();
        System.assertEquals(0, [SELECT COUNT() FROM MarketingConsentLog__c],
            'backfill must not write log rows (AC1)');
    }

    /** T2: insert with a non-blank status logs with a NULL old value —
     *  this is the shape the SCRUM-359 migration runs through. */
    @isTest
    static void auditLog_insertWithGiven_writesRowWithBlankOld() {
        User w = userWithPS('SCRUM531_MarketingConsent_Write');
        Test.startTest();
        System.runAs(w) {
            insert new Contact(LastName = 'Insert531',
                MarketingConsentStatus__c = 'Einwilligung_erteilt',
                MarketingConsentDate__c = Date.today(),
                MarketingConsentSource__c = 'Veranstaltung');
        }
        Test.stopTest();
        List<MarketingConsentLog__c> logs =
            [SELECT Old_Status__c, New_Status__c, Change_Type__c
             FROM MarketingConsentLog__c];
        System.assertEquals(1, logs.size());
        System.assertEquals(null, logs[0].Old_Status__c,
            'insert with an explicit status has no old value (null)');
        System.assertEquals('Einwilligung_erteilt', logs[0].New_Status__c);
        System.assertEquals('Manuell', logs[0].Change_Type__c);
    }

    /** T4/AC5: withdrawn or expired may only be re-granted with BOTH a new
     *  date AND a new source; one unchanged value is refused and the state
     *  survives the refusal. */
    @isTest
    static void regrantProtection_refusesUnchangedDateOrSource() {
        User w = userWithPS('SCRUM531_MarketingConsent_Write');
        Date d1 = Date.today().addMonths(-3);
        Contact c;
        Test.startTest();
        System.runAs(w) {
            c = new Contact(LastName = 'Guard531',
                MarketingConsentStatus__c = 'Einwilligung_erteilt',
                MarketingConsentDate__c = d1,
                MarketingConsentSource__c = 'Web_Formular');
            insert c;
            c.MarketingConsentStatus__c = 'Einwilligung_widerrufen';
            update c;
            // 1) unchanged date AND source -> refused
            try {
                c.MarketingConsentStatus__c = 'Einwilligung_erteilt';
                update c;
                System.assert(false, 're-grant with unchanged date AND source must be refused');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('neuen'),
                    'message names the requirement: ' + e.getMessage());
            }
            // 2) new date, unchanged source -> still refused
            try {
                c.MarketingConsentStatus__c = 'Einwilligung_erteilt';
                c.MarketingConsentDate__c = Date.today().addMonths(-1);
                update c;
                System.assert(false, 're-grant with unchanged source must be refused');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('neuen'),
                    'message names the requirement: ' + e.getMessage());
            }
            // 3) new date + new source -> allowed
            c.MarketingConsentStatus__c = 'Einwilligung_erteilt';
            c.MarketingConsentDate__c = Date.today().addMonths(-1);
            c.MarketingConsentSource__c = 'Telefonat';
            update c;
            // 4) expired shape: re-grant with unchanged values -> refused too
            c.MarketingConsentStatus__c = 'Einwilligung_abgelaufen';
            update c;
            try {
                c.MarketingConsentStatus__c = 'Einwilligung_erteilt';
                update c; // date+source unchanged since step 3
                System.assert(false, 're-grant from expired with unchanged values must be refused');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('neuen'),
                    'message names the requirement: ' + e.getMessage());
            }
        }
        Test.stopTest();
        Contact check = [SELECT MarketingConsentStatus__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Einwilligung_abgelaufen', check.MarketingConsentStatus__c,
            'the refused re-grant left the status unchanged');
    }

    /** AC3: renewal while the status stays erteilt (new date + new source) is
     *  allowed and — being no status change — logs nothing. */
    @isTest
    static void renewal_whileGiven_allowsNewDateAndSource() {
        User w = userWithPS('SCRUM531_MarketingConsent_Write');
        // SCRUM-535: the expected date is computed ONCE, outside the runAs block,
        // and bound as a literal: set inside, asserted outside. Set and assert then
        // compare the SAME value — no Date.today() is evaluated twice across the
        // user-context boundary (inside UTC 00:00-08:00 the runner and the test
        // user can sit on different calendar days — the latent defect).
        Date expected = Date.today().addMonths(-1);
        Contact c;
        Test.startTest();
        System.runAs(w) {
            // Fixture INSIDE runAs: a Contact insert outside the runAs block after the
            // setup DML (User/PSA) trips MIXED_DML_OPERATION (measured 15.12. in the
            // first run); inside runAs this matches the passing audit tests.
            c = new Contact(LastName = 'Renew531',
                MarketingConsentStatus__c = 'Einwilligung_erteilt',
                MarketingConsentDate__c = Date.today().addMonths(-3),
                MarketingConsentSource__c = 'Web_Formular');
            insert c;
            c.MarketingConsentDate__c = expected;
            c.MarketingConsentSource__c = 'Veranstaltung';
            update c;
        }
        Test.stopTest();
        Contact check = [SELECT MarketingConsentStatus__c, MarketingConsentDate__c,
                                MarketingConsentSource__c
                         FROM Contact WHERE Id = :c.Id];
        System.assertEquals('Einwilligung_erteilt', check.MarketingConsentStatus__c);
        System.assertEquals(expected, check.MarketingConsentDate__c);
        System.assertEquals('Veranstaltung', check.MarketingConsentSource__c);
        System.assertEquals(1, [SELECT COUNT() FROM MarketingConsentLog__c],
            'the grant logged once; the renewal (no status change) logged nothing');
    }

    /** T5/AC2: erteilt requires date AND source; no future dates. */
    @isTest
    static void validationRules_givenNeedsDateAndSourceNoFuture() {
        User w = userWithPS('SCRUM531_MarketingConsent_Write');
        Test.startTest();
        System.runAs(w) {
            // A) erteilt without date -> refused (VR1)
            try {
                insert new Contact(LastName = 'VR531a',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentSource__c = 'Web_Formular');
                System.assert(false, 'erteilt without date must be refused');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('Einwilligungsquelle'),
                    'VR1 message expected: ' + e.getMessage());
            }
            // B) erteilt without source -> refused (VR1)
            try {
                insert new Contact(LastName = 'VR531b',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentDate__c = Date.today());
                System.assert(false, 'erteilt without source must be refused');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('Einwilligungsquelle'),
                    'VR1 message expected: ' + e.getMessage());
            }
            // C) future date -> refused (VR2)
            try {
                insert new Contact(LastName = 'VR531c',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentDate__c = Date.today().addDays(10),
                    MarketingConsentSource__c = 'Web_Formular');
                System.assert(false, 'future consent date must be refused');
            } catch (DmlException e) {
                System.assert(e.getMessage().contains('Zukunft'),
                    'VR2 message expected: ' + e.getMessage());
            }
            // D) valid record -> accepted
            insert new Contact(LastName = 'VR531d',
                MarketingConsentStatus__c = 'Einwilligung_erteilt',
                MarketingConsentDate__c = Date.today(),
                MarketingConsentSource__c = 'Schriftlich');
        }
        Test.stopTest();
        System.assertEquals(1, [SELECT COUNT() FROM Contact WHERE LastName = 'VR531d'],
            'the valid consent record saved');
    }
}
