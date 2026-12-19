/**
 * [SCRUM-531] Handler for the marketing consent trigger (design §1).
 *
 * Two responsibilities:
 *   1. guardRegrant   AC5: a contact whose status is withdrawn or expired may
 *                     only be re-granted ('Einwilligung_erteilt') with BOTH a
 *                     new consent date AND a new source — one unchanged value
 *                     is refused with a clear message. Renewal while the status
 *                     stays 'erteilt' (new date + new source) is explicitly
 *                     allowed (AC3). From blank (pre-backfill) to 'erteilt'
 *                     only validation rule 1 applies.
 *   2. writeAuditLog  AC6: exactly one MarketingConsentLog__c row per status
 *                     change (old != new), who = CreatedById, when =
 *                     CreatedDate of the log row. Exemption: blank ->
 *                     'Keine_Einwilligung' logs nothing, so the 696-row
 *                     go-live backfill does not flood the trail. Insert with a
 *                     non-blank status logs with an empty old value — the
 *                     later SCRUM-359 migration stays traceable.
 *
 * Change type: MarketingConsentExpiryBatch sets SYSTEM_CHANGE around its DML
 * (transaction-local, reset in finally); the handler then writes
 * Change_Type__c = 'Automatisch', otherwise 'Manuell'.
 *
 * without sharing (house: SCRUM453ContactLeftHandler): the audit must be
 * written regardless of the acting user's record visibility; the log DML still
 * runs in the acting user's FLS mode (house finding SCRUM-505) — hence the
 * Write/System permission sets carry create/edit on the log object.
 *
 * Governor limits: one pass over Trigger.new, one bulk insert of the log rows,
 * no SOQL in loops. No Contact field is written -> no recursion.
 */
public without sharing class MarketingConsentLogHandler {

    public static final String ST_NONE = 'Keine_Einwilligung';
    public static final String ST_GIVEN = 'Einwilligung_erteilt';
    public static final String ST_WITHDRAWN = 'Einwilligung_widerrufen';
    public static final String ST_EXPIRED = 'Einwilligung_abgelaufen';

    /** Set by MarketingConsentExpiryBatch around its DML; transaction-local. */
    public static Boolean SYSTEM_CHANGE = false;

    /**
     * [SCRUM-544 Rev 2 / ADR-7] Set by ContactLoeschanfrageHandler around the
     * DSGVO-Rueckzug-Restore DML; transaction-local, reset in finally. Scoped
     * bypass for guardRegrant ONLY: a withdrawal restores the pre-request
     * consent (user decision O-4/24842) without a new date+source — that is
     * not a manual repeat-grant. Default false => guard behaviour unchanged
     * (SCRUM531MarketingConsentTest must stay green untouched).
     */
    public static Boolean SYSTEM_RESTORE = false;

    /** AC5: re-grant protection. Runs in before update, so addError refuses
     *  the whole save — the withdrawn/expired status and its date/source stay. */
    public static void guardRegrant(List<Contact> newRecords, Map<Id, Contact> oldMap) {
        if (SYSTEM_RESTORE) {
            return; // SCRUM-544 O-4: system-initiated restore, not a repeat grant (ADR-7)
        }
        for (Contact c : newRecords) {
            Contact o = oldMap.get(c.Id);
            if (o == null) {
                continue;
            }
            String oldStatus = nz(o.MarketingConsentStatus__c);
            String newStatus = nz(c.MarketingConsentStatus__c);
            if (newStatus != ST_GIVEN) {
                continue;
            }
            if (oldStatus != ST_WITHDRAWN && oldStatus != ST_EXPIRED) {
                continue; // blank (pre-backfill) or 'Keine_Einwilligung': VR1 governs
            }
            Boolean sameDate = c.MarketingConsentDate__c == o.MarketingConsentDate__c;
            Boolean sameSource = c.MarketingConsentSource__c == o.MarketingConsentSource__c;
            if (sameDate || sameSource) {
                c.addError('Wieder-Erteilung einer widerrufenen/abgelaufenen Einwilligung '
                    + 'ist nur mit einem neuen Datum UND einer neuen Quelle erlaubt. '
                    + 'Bitte sowohl das Einwilligungsdatum als auch die Quelle aendern.');
            }
        }
    }

    /** AC6: one log row per status change; bulkified single insert. */
    public static void writeAuditLog(List<Contact> newRecords, Map<Id, Contact> oldMap) {
        List<MarketingConsentLog__c> logs = new List<MarketingConsentLog__c>();
        for (Contact c : newRecords) {
            String oldStatus = (oldMap != null && oldMap.containsKey(c.Id))
                ? nz(oldMap.get(c.Id).MarketingConsentStatus__c) : '';
            String newStatus = nz(c.MarketingConsentStatus__c);
            if (oldStatus == newStatus) {
                continue; // no status change (includes both-blank inserts/updates)
            }
            if (oldStatus == '' && newStatus == ST_NONE) {
                continue; // go-live backfill exemption (AC1) — 696 blank rows stay silent
            }
            logs.add(new MarketingConsentLog__c(
                Contact__c = c.Id,
                Old_Status__c = oldStatus,
                New_Status__c = newStatus,
                Change_Type__c = SYSTEM_CHANGE ? 'Automatisch' : 'Manuell'));
        }
        if (!logs.isEmpty()) {
            insert logs;
        }
    }

    private static String nz(String v) {
        return v == null ? '' : v;
    }
}
