/**
 * [SCRUM-531] One-off go-live helpers (design §4), run via anonymous Apex
 * after the deploy. NOT a trigger, NOT scheduled — explicit, counted runs.
 *
 * backfillNoConsent  AC1: every contact with a blank status switches to
 *   'Keine_Einwilligung'. The trigger exempts blank -> Keine_Einwilligung,
 *   so the backfill writes no log rows. The four legacy SCRUM-359 records
 *   (NewsletterConsent__c = true) are EXCLUDED: the migration step waits for
 *   the PO/user veto window (SCRUM-531 comment 24631) and nothing may touch
 *   those records before it closes.
 *
 * migrateLegacy      M1 migration (PO decision 24631) — NOT EXECUTED until
 *   the veto window closes. The legacy records switch to 'Einwilligung
 *   erteilt' with their old ConsentDate__c and the dedicated legacy source
 *   (Legacy_Uebernahme — honest provenance, no fabricated business source).
 *   Runs through the trigger, so every migrated row is audit-traceable.
 *   Legacy dates older than 24 months expire on the first batch run — correct
 *   per PO comment 24631, no special case.
 *
 * Both return the number of updated contacts; the caller reports the counts.
 */
public without sharing class MarketingConsentGoLive {

    public static Integer backfillNoConsent() {
        List<Contact> blank = [
            SELECT Id, NewsletterConsent__c FROM Contact
            WHERE MarketingConsentStatus__c = null
        ];
        List<Contact> toUpdate = new List<Contact>();
        for (Contact c : blank) {
            if (c.NewsletterConsent__c == true) {
                continue; // legacy SCRUM-359 record — veto window, do not touch
            }
            c.MarketingConsentStatus__c = MarketingConsentLogHandler.ST_NONE;
            toUpdate.add(c);
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        return toUpdate.size();
    }

    public static Integer migrateLegacy() {
        List<Contact> legacy = [
            SELECT Id, ConsentDate__c FROM Contact
            WHERE NewsletterConsent__c = true
        ];
        List<Contact> toUpdate = new List<Contact>();
        for (Contact c : legacy) {
            c.MarketingConsentStatus__c = MarketingConsentLogHandler.ST_GIVEN;
            c.MarketingConsentDate__c = c.ConsentDate__c;
            c.MarketingConsentSource__c = 'Legacy_Uebernahme';
            toUpdate.add(c);
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        return toUpdate.size();
    }
}
