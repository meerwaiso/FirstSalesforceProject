/**
 * [SCRUM-531] Batch tests (T3, AC3/AC4): only 'Einwilligung erteilt' with a
 * consent date at least 24 months old expires; the change is logged as
 * Automatisch; withdrawn and no-consent records never change; a fresh consent
 * survives; more than 200 records cross the chunk boundary; the SYSTEM_CHANGE
 * marker is reset in finally.
 *
 * Semantics under test: expired when date + 24 months <= today, i.e.
 * date <= Date.today().addMonths(-24) — the boundary record (date == cutoff)
 * expires, the day-fresh one does not.
 *
 * Fixtures: ONE bulk insert per method (house bulk rule: separate insert
 * statements = separate trigger invocations, which would distort the log
 * counts).
 *
 * FLS-Gate (SCRUM-442): this class touches the new consent fields, so every
 * business DML/SOQL runs INSIDE System.runAs with the Write permission set;
 * setup DML (User, PermissionSetAssignment) goes strictly first, then the
 * timed block — the reverse order trips MIXED_DML_OPERATION (measured in the
 * first CI run of this PR). The batch therefore executes under a user whose
 * real FLS covers status (edit), date/source (read) and the log object
 * (create+edit incl. Contact__c): the trigger's log DML rides the acting
 * user's FLS mode (house finding SCRUM-505).
 */
@isTest
private class SCRUM531MarketingConsentExpiryTest {

    private static Integer userSeq = 0;

    /** Standard User + Write permission set. SETUP DML only — call before runAs. */
    private static User userWithWritePS() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        userSeq++;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Expiry531',
            Alias = 'ex531',
            Email = 'expiry531_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'expiry531_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE fails in this org (verified in SCRUM-359)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here (verified in SCRUM-359)
        );
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM531_MarketingConsent_Write' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        return u;
    }

    /** AC3/AC4 core: old erteilt expires (incl. the boundary), recent erteilt
     *  survives, withdrawn/no consent never change, expiries log Automatisch. */
    @isTest
    static void batch_expiresOnlyOldGiven_asAutomatisch() {
        User w = userWithWritePS(); // SETUP DML first (house MIXED_DML order)
        Test.startTest();
        System.runAs(w) {
            // SCRUM-535: cutoff AND fixtures are built INSIDE the runAs block —
            // the batch computes its own cutoff inside execute() under the runAs
            // user's timezone, so fixtures and batch must share ONE "today"
            // context. Built outside (runner TZ), the two zones can sit on
            // different calendar days (UTC 00:00-08:00) and the boundary record
            // flips by exactly one day — the latent defect this ticket fixes.
            Date cutoff = Date.today().addMonths(-24);
            List<Contact> fixtures = new List<Contact>{
                new Contact(LastName = 'Exp531Old',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentDate__c = cutoff.addDays(-1),
                    MarketingConsentSource__c = 'Web_Formular'),
                new Contact(LastName = 'Exp531Boundary',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentDate__c = cutoff,
                    MarketingConsentSource__c = 'Web_Formular'),
                new Contact(LastName = 'Exp531Recent',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentDate__c = cutoff.addDays(1),
                    MarketingConsentSource__c = 'Web_Formular'),
                new Contact(LastName = 'Exp531Withdrawn',
                    MarketingConsentStatus__c = 'Einwilligung_widerrufen',
                    MarketingConsentDate__c = cutoff.addDays(-10),
                    MarketingConsentSource__c = 'Web_Formular'),
                new Contact(LastName = 'Exp531None',
                    MarketingConsentStatus__c = 'Keine_Einwilligung',
                    MarketingConsentDate__c = cutoff.addDays(-10),
                    MarketingConsentSource__c = 'Web_Formular')
            };
            insert fixtures; // ONE bulk insert = ONE trigger pass
            new MarketingConsentExpiryBatch().execute(null);

            Map<String, Contact> byName = new Map<String, Contact>();
            for (Contact c : [SELECT LastName, MarketingConsentStatus__c
                              FROM Contact WHERE LastName LIKE 'Exp531%']) {
                byName.put(c.LastName, c);
            }
            System.assertEquals(5, byName.size(), 'all five fixtures present');
            System.assertEquals('Einwilligung_abgelaufen', byName.get('Exp531Old').MarketingConsentStatus__c,
                'date < cutoff expires (AC3)');
            System.assertEquals('Einwilligung_abgelaufen', byName.get('Exp531Boundary').MarketingConsentStatus__c,
                'boundary date == cutoff expires: Datum + 24 Monate <= heute');
            System.assertEquals('Einwilligung_erteilt', byName.get('Exp531Recent').MarketingConsentStatus__c,
                'fresh consent survives');
            System.assertEquals('Einwilligung_widerrufen', byName.get('Exp531Withdrawn').MarketingConsentStatus__c,
                'AC4: withdrawn never changes');
            System.assertEquals('Keine_Einwilligung', byName.get('Exp531None').MarketingConsentStatus__c,
                'AC4: no consent never changes');

            List<MarketingConsentLog__c> auto =
                [SELECT Old_Status__c, New_Status__c FROM MarketingConsentLog__c
                 WHERE Change_Type__c = 'Automatisch'];
            System.assertEquals(2, auto.size(), 'exactly the two expiries are logged as Automatisch');
            for (MarketingConsentLog__c l : auto) {
                System.assertEquals('Einwilligung_erteilt', l.Old_Status__c);
                System.assertEquals('Einwilligung_abgelaufen', l.New_Status__c);
            }
        }
        Test.stopTest();
        System.assertEquals(false, MarketingConsentLogHandler.SYSTEM_CHANGE,
            'SYSTEM_CHANGE marker reset in finally');
    }

    /** Chunking: 250 expired records cross the 200-per-update boundary and
     *  every one is expired and logged. */
    @isTest
    static void batch_handlesMoreThanOneChunk() {
        User w = userWithWritePS(); // SETUP DML first (house MIXED_DML order)
        Test.startTest();
        System.runAs(w) {
            // SCRUM-535: cutoff + fixtures INSIDE the runAs block — one "today"
            // context shared with the batch (see batch_expiresOnlyOldGiven above).
            Date cutoff = Date.today().addMonths(-24);
            List<Contact> fixtures = new List<Contact>();
            for (Integer i = 0; i < 250; i++) {
                fixtures.add(new Contact(LastName = 'Exp531Chunk',
                    MarketingConsentStatus__c = 'Einwilligung_erteilt',
                    MarketingConsentDate__c = cutoff.addDays(-1),
                    MarketingConsentSource__c = 'Web_Formular'));
            }
            insert fixtures; // ONE bulk insert
            new MarketingConsentExpiryBatch().execute(null);

            System.assertEquals(0,
                [SELECT COUNT() FROM Contact
                 WHERE LastName = 'Exp531Chunk' AND MarketingConsentStatus__c = 'Einwilligung_erteilt'],
                'all 250 expired across the chunk boundary');
            System.assertEquals(250,
                [SELECT COUNT() FROM MarketingConsentLog__c WHERE Change_Type__c = 'Automatisch'],
                'one Automatisch row per expired contact');
        }
        Test.stopTest();
    }

    /** Empty run: nothing to expire -> no DML, marker stays false, no errors. */
    @isTest
    static void batch_nothingToExpire_isNoOp() {
        User w = userWithWritePS(); // SETUP DML first (house MIXED_DML order)
        Test.startTest();
        System.runAs(w) {
            new MarketingConsentExpiryBatch().execute(null);
            System.assertEquals(0, [SELECT COUNT() FROM MarketingConsentLog__c],
                'no expiries, no log rows');
        }
        Test.stopTest();
        System.assertEquals(false, MarketingConsentLogHandler.SYSTEM_CHANGE);
    }
}