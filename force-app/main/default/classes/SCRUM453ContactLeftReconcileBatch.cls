/**
 * [SCRUM-517] Nightly reconcile of the SCRUM-453 Account aggregates
 * (Contacts_Without_Mark__c / Contacts_Left_Count__c / Last_Contact_Left_Date__c).
 *
 * ADR-3 Schritt 4: since SCRUM-453 the aggregates are written synchronously by
 * ContactLeftGuardTrigger -> SCRUM453ContactLeftHandler.recompute (SYSTEM_MODE
 * since 517, so any saving user works). This batch is the authoritative heal:
 * full recompute of EVERY Account that has Contact activity, chunked à 200, in
 * admin context. Marks are authoritative within 24 h regardless of who saved a
 * Contact — the same repair pattern as AccountLastContactRebuilder (SCRUM-504)
 * and OpportunityStallBatch (SCRUM-505).
 *
 * Scope: `Id IN (SELECT AccountId FROM Contact)` — Accounts WITHOUT any Contact
 * are skipped on purpose. Their aggregates are only ever 0/0/null, and the only
 * way they could go stale is a Contact delete, which the trigger already heals
 * synchronously. Skipping them keeps the Vollbestand small (house governor note:
 * ~700 Accounts -> 4 chunks; recompute = 1 Account-Query + 2 SOQL + 1 DML per
 * chunk, all within limits).
 *
 * Idempotent: handler.recompute compares against current values and writes only
 * changed Accounts — a second run writes 0 (SCRUM-504 rebuilder contract).
 *
 * Scheduling is an ORG step (System.schedule, house rule — CronTrigger is not
 * queryable via `sf data query -t`), proposed CRON in the scheduler class.
 */
global without sharing class SCRUM453ContactLeftReconcileBatch implements Database.Batchable<sObject>, Database.Stateful {

    private final Set<Id> processed = new Set<Id>();

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            'SELECT Id FROM Account WHERE Id IN (SELECT AccountId FROM Contact WHERE AccountId != null)');
    }

    global void execute(Database.BatchableContext bc, List<Account> scope) {
        Set<Id> ids = new Set<Id>();
        for (Account a : scope) {
            ids.add(a.Id);
        }
        SCRUM453ContactLeftHandler.recompute(ids);
        processed.addAll(ids);
    }

    global void finish(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO,
            'SCRUM-517 reconcile finished: ' + processed.size() + ' Accounts rechecked');
    }
}