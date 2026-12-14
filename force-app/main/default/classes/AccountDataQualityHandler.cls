/**
 * [SCRUM-529] Trigger logic dispatcher (house form 516/476/487: one trigger
 * per concern, handler owns the logic, exceptions caught at the LOWEST level —
 * an account/contact save never dies because of scoring).
 *
 * RECURSION TERMINATION (no static guard needed, house 516 reasoning):
 * AccountDataQualityService.computeForAccounts writes ONLY
 * Data_Quality_Score__c / Data_Quality_Luecken__c on fresh sObjects. The
 * resulting nested after-update firing sees NO change in the relevant fields
 * (Industry, Website, Phone, Street, City, PostalCode, Country) — so it does
 * nothing and issues no further DML. Depth is exactly 2 by construction.
 *
 * The contact path (ContactDataQualityTrigger) hands over Account Ids; the
 * handler queries the accounts and calls the same service — one definition of
 * the score, no drift.
 *
 * @author developer-agent
 * @date 2026-12-14
 */
public without sharing class AccountDataQualityHandler {

    // SCRUM-529 diagnostics — see AccountDataQualityService: the Prod
    // validation zeroed every score with the real error swallowed. These
    // counters let a test NAME whether the trigger never fired (hInv=0),
    // the handler caught something (hErr) or the service write failed.
    public static Integer handlerInvocations = 0;
    public static String  lastHandlerFailure;

    /** after insert: score every new account (AC: score from go-live on). */
    public static void handleAfterInsert(List<Account> newAccounts) {
        handlerInvocations++;
        if (newAccounts == null || newAccounts.isEmpty()) {
            return;
        }
        try {
            AccountDataQualityService.computeForAccounts(newAccounts);
        } catch (Exception e) {
            lastHandlerFailure = e.getTypeName() + ': ' + e.getMessage();
            System.debug(LoggingLevel.WARN,
                'SCRUM-529 scoring skipped on insert: ' + e.getMessage());
        }
    }

    /**
     * after update: recompute only when a relevant field changed
     * (old-vs-new). The nested firing from the service's own write sees no
     * relevant change and stops.
     */
    public static void handleAfterUpdate(List<Account> newAccounts,
                                         Map<Id, Account> oldMap) {
        handlerInvocations++;
        List<Account> recompute = new List<Account>();
        for (Account a : newAccounts) {
            Account old = oldMap.get(a.Id);
            if (old == null) {
                continue; // defensive: updates always carry oldMap
            }
            if (relevantChanged(old, a)) {
                recompute.add(a);
            }
        }
        if (recompute.isEmpty()) {
            return;
        }
        try {
            AccountDataQualityService.computeForAccounts(recompute);
        } catch (Exception e) {
            lastHandlerFailure = e.getTypeName() + ': ' + e.getMessage();
            System.debug(LoggingLevel.WARN,
                'SCRUM-529 scoring skipped on update: ' + e.getMessage());
        }
    }

    /**
     * Contact path: recompute the given accounts (contact inserted, email
     * added/removed, contact deleted, contact moved to another account —
     * old AND new account are both in the set, decided by the trigger).
     */
    public static void handleAccountIds(Set<Id> accountIds) {
        handlerInvocations++;
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        try {
            List<Account> accounts = [
                SELECT Id, Industry, Website, Phone, BillingStreet,
                       BillingCity, BillingPostalCode, BillingCountry,
                       Data_Quality_Score__c, Data_Quality_Luecken__c
                FROM Account
                WHERE Id IN :accountIds
            ];
            AccountDataQualityService.computeForAccounts(accounts);
        } catch (Exception e) {
            lastHandlerFailure = e.getTypeName() + ': ' + e.getMessage();
            System.debug(LoggingLevel.WARN,
                'SCRUM-529 scoring skipped (contact path): ' + e.getMessage());
        }
    }

    /** The seven score-relevant account fields (design §3; the billing
     *  address on Account is BillingStreet/BillingCity/BillingPostalCode/
     *  BillingCountry — plain Street/City do not exist on Account, measured
     *  compile error "No such column 'Street' on entity 'Account'"). */
    private static Boolean relevantChanged(Account o, Account n) {
        return o.Industry != n.Industry
            || o.Website != n.Website
            || o.Phone != n.Phone
            || o.BillingStreet != n.BillingStreet
            || o.BillingCity != n.BillingCity
            || o.BillingPostalCode != n.BillingPostalCode
            || o.BillingCountry != n.BillingCountry;
    }
}