/**
 * [SCRUM-531] Daily expiry batch (AC3/AC4, design §3).
 *
 * 'Einwilligung erteilt' with a consent date at least 24 months old switches
 * to 'Einwilligung_abgelaufen'; the trigger logs the change as Automatisch
 * (SYSTEM_CHANGE marker). Only 'erteilt' enters the query, so withdrawn and
 * no-consent records never change (AC4). Renewal (new date) restarts the
 * 24-month clock because the query keys on the stored date (AC3).
 *
 * Semantics: expired when date + 24 months <= today, i.e. date <= today-24m —
 * consistent with the MarketingConsentExpiresOn__c formula and the 30-day
 * report gate.
 *
 * Schedule: daily 02:00 via System.schedule. Test-Org: Developer schedules
 * after deploy (evidence: System.schedule accepted, AsyncApexJob visible after
 * first run); Prod: DevOps at release. The runner user needs
 * SCRUM531_MarketingConsent_System (status editable + log create/edit).
 *
 * Bounded query, 200-record chunks, one update per chunk on FRESH sObjects
 * (house 459: update rewrites every cached field — a queried record would
 * carry all its fields back). No SOQL in loops.
 */
public without sharing class MarketingConsentExpiryBatch implements Schedulable {

    public static final String CRON_DAILY_0200 = '0 0 2 * * ?';

    public void execute(SchedulableContext sc) {
        Date cutoff = Date.today().addMonths(-24);
        List<Contact> expired = [
            SELECT Id FROM Contact
            WHERE MarketingConsentStatus__c = 'Einwilligung_erteilt'
              AND MarketingConsentDate__c <= :cutoff
        ];
        if (expired.isEmpty()) {
            return;
        }
        MarketingConsentLogHandler.SYSTEM_CHANGE = true;
        try {
            Integer total = expired.size();
            for (Integer start = 0; start < total; start += 200) {
                List<Contact> chunk = new List<Contact>();
                Integer endIdx = Math.min(start + 200, total);
                for (Integer i = start; i < endIdx; i++) {
                    chunk.add(new Contact(
                        Id = expired[i].Id,
                        MarketingConsentStatus__c = MarketingConsentLogHandler.ST_EXPIRED));
                }
                update chunk;
            }
        } finally {
            MarketingConsentLogHandler.SYSTEM_CHANGE = false;
        }
    }
}
