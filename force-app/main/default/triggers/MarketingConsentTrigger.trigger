/**
 * [SCRUM-531] Contact trigger for the marketing consent (AC2-AC6, design §1).
 *
 * before update : re-grant protection (AC5) — a withdrawn/expired consent may
 *                 only be re-granted with BOTH a new date and a new source.
 * after insert/update : audit trail (AC6) — exactly one MarketingConsentLog__c
 *                 row per status change, including the go-live backfill
 *                 exemption (blank -> Keine_Einwilligung logs nothing).
 *
 * One Trigger per object (house rule, SCRUM-384). Handler: MarketingConsentLogHandler.
 * No Contact field is written here -> no recursion. Bulkified: log rows are
 * collected and inserted once; no SOQL in loops.
 */
trigger MarketingConsentTrigger on Contact (before update, after insert, after update) {
    if (Trigger.isBefore) {
        MarketingConsentLogHandler.guardRegrant(Trigger.new, Trigger.oldMap);
    } else {
        MarketingConsentLogHandler.writeAuditLog(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
    }
}
