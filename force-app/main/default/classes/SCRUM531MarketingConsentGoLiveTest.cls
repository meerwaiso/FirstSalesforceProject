/**
 * [SCRUM-531] Coverage for MarketingConsentGoLive (CI Apex gate: >=75% per
 * delta class — the class sat at 0% and reddened 'Metadata, Apex & Session
 * Smoke' on head 6e1fd21). Review round 1 prescribed the fixtures and asserts.
 *
 * FLS-Gate (SCRUM-442) discipline: setup DML (User, PermissionSetAssignment)
 * strictly first, then ALL business DML/SOQL inside System.runAs — the reverse
 * order trips MIXED_DML_OPERATION. The acting user carries TWO permission
 * sets: SCRUM531_MarketingConsent_Write (status edit + log create/edit; house
 * finding SCRUM-505: the trigger's log DML runs in the user's FLS mode) AND
 * SCRUM359_NewsletterConsent — fixtures and both helpers touch the SCRUM-359
 * fields (NewsletterConsent__c, ConsentDate__c: the migration targets), which
 * the Write PS deliberately does NOT name (never widen a released PS). Honest
 * real-world analogue: devops-agent, the only user that ran the live backfill
 * in Test-Org, holds both sets.
 *
 * Picklist-default fact that shapes both fixtures: a fresh insert can NEVER
 * carry a blank status — the field default 'Keine_Einwilligung' applies. The
 * blank (null) status, the shape the 692 pre-field contacts really have, only
 * exists via an update to null. That transition itself writes one Manuell log
 * row (old != new, not exempt), so the helpers' own silence is proven by
 * comparing the log count before and after the call, not by an absolute zero.
 *
 * Veto window (PO comment 24631): running migrateLegacy() inside @isTest does
 * NOT touch the live veto window — the test transaction rolls back; the window
 * governs the live org only. The 4 legacy records stay untouched in Test-Org.
 */
@isTest
private class SCRUM531MarketingConsentGoLiveTest {

    private static Integer userSeq = 0;

    /** Standard User + Write AND SCRUM359 permission sets. SETUP DML only. */
    private static User userWithPS() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        userSeq++;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'GoLive531',
            Alias = 'gl531',
            Email = 'golive531_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'golive531_' + userSeq + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE fails in this org (verified in SCRUM-359)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here (verified in SCRUM-359)
        );
        insert u;
        // Write PS: the new consent fields + the log object. SCRUM359 PS: the
        // legacy fields the fixtures and the migration helper touch (class doc).
        for (String psName : new List<String>{
                'SCRUM531_MarketingConsent_Write', 'SCRUM359_NewsletterConsent' }) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    /** AC1 backfill: blank -> 'Keine_Einwilligung', legacy record untouched,
     *  the backfill itself writes ZERO log rows (count unchanged). */
    @isTest
    static void backfill_setsBlankToNone_skipsLegacy_writesNoLog() {
        User w = userWithPS(); // SETUP DML first (house MIXED_DML order)
        Test.startTest();
        System.runAs(w) {
            Contact blank = new Contact(LastName = 'GoLive531Blank');
            // The SCRUM-359 validation rule requires a consent date whenever the
            // legacy checkbox is true (all 4 real legacy records carry one).
            Contact legacy = new Contact(LastName = 'GoLive531Legacy',
                NewsletterConsent__c = true,
                ConsentDate__c = Date.today().addDays(-10));
            insert new List<Contact>{ blank, legacy }; // ONE bulk insert (house bulk rule)
            // Default picklist made both 'Keine_Einwilligung'; null them to reach
            // the pre-field shape the backfill query actually selects. These two
            // scaffolding transitions write 2 Manuell rows (Keine -> null).
            blank.MarketingConsentStatus__c = null;
            legacy.MarketingConsentStatus__c = null;
            update new List<Contact>{ blank, legacy };
            System.assertEquals(2, [SELECT COUNT() FROM MarketingConsentLog__c],
                'scaffolding: the two nulling transitions each log one Manuell row');

            Integer backfilled = MarketingConsentGoLive.backfillNoConsent();
            System.assertEquals(1, backfilled,
                'only the blank non-legacy contact is backfilled (legacy is skipped)');

            Contact a = [SELECT MarketingConsentStatus__c FROM Contact WHERE Id = :blank.Id];
            Contact b = [SELECT MarketingConsentStatus__c FROM Contact WHERE Id = :legacy.Id];
            System.assertEquals('Keine_Einwilligung', a.MarketingConsentStatus__c,
                'blank contact switched to Keine_Einwilligung (AC1)');
            System.assertEquals(true, b.MarketingConsentStatus__c == null,
                'legacy record (NewsletterConsent__c=true) stays untouched — veto window 24631');
            System.assertEquals(2, [SELECT COUNT() FROM MarketingConsentLog__c],
                'the backfill wrote ZERO log rows (exemption blank -> Keine_Einwilligung)');
        }
        Test.stopTest();
    }

    /** M1 migration per PO 24631: legacy record becomes 'Einwilligung_erteilt'
     *  with the old date and source 'Legacy_Uebernahme'; exactly one Manuell
     *  log row per migrated contact with a blank old status. */
    @isTest
    static void migrateLegacy_givenWithOldDateSource_writesOneManualRowEach() {
        User w = userWithPS(); // SETUP DML first (house MIXED_DML order)
        Date oldDate = Date.today().addDays(-30);
        Test.startTest();
        System.runAs(w) {
            Contact legacy = new Contact(LastName = 'GoLive531Mig',
                NewsletterConsent__c = true,
                ConsentDate__c = oldDate);
            insert legacy; // ONE insert; default status 'Keine_Einwilligung' applies
            legacy.MarketingConsentStatus__c = null; // pre-field shape (scaffolding, 1 log row)
            update legacy;

            Integer migrated = MarketingConsentGoLive.migrateLegacy();
            System.assertEquals(1, migrated, 'the one legacy record is migrated');

            Contact check = [SELECT MarketingConsentStatus__c, MarketingConsentDate__c,
                                    MarketingConsentSource__c
                             FROM Contact WHERE Id = :legacy.Id];
            System.assertEquals('Einwilligung_erteilt', check.MarketingConsentStatus__c,
                'migrated record carries Consent given');
            System.assertEquals(oldDate, check.MarketingConsentDate__c,
                'the old ConsentDate__c is carried over (PO 24631 point 1)');
            System.assertEquals('Legacy_Uebernahme', check.MarketingConsentSource__c,
                'dedicated legacy source — no fabricated business source');

            List<MarketingConsentLog__c> mig =
                [SELECT Old_Status__c, New_Status__c, Change_Type__c
                 FROM MarketingConsentLog__c
                 WHERE New_Status__c = 'Einwilligung_erteilt' AND Change_Type__c = 'Manuell'];
            System.assertEquals(1, mig.size(), 'exactly one log row per migrated contact');
            System.assertEquals(true, String.isBlank(mig[0].Old_Status__c),
                'old status blank (the record was null before the migration)');
            System.assertEquals(2, [SELECT COUNT() FROM MarketingConsentLog__c],
                '1 scaffolding row (Keine -> null) + 1 migration row');
        }
        Test.stopTest();
    }
}