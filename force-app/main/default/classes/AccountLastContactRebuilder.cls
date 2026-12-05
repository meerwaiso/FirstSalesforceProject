/**
 * SCRUM-504: Bestandsmigration / Nachtlauf — füllt die Account-Rollup-Felder
 * (Last_Contact_Date__c / Last_Contact_Channel__c / Last_Contact_By__c) rückwirkend.
 *
 * Batch über ALLE Accounts (Chunk 200, Template 413/403), pro Chunk recompute(Ids).
 * mustWrite im Handler → 2. Lauf ohne Datenänderung = 0 Writes (idempotent); der
 * Nachtlauf fängt zusätzlich den zeitbasierten Event-Übergang „Termin endet"
 * (ADR-4). finish = no-op (Haus 413/403).
 *
 * Registrierung des Nachtlaufs ist ein Org-Schritt (LAUFZEIT-Objekt, kein
 * Metadata-Deploy) — siehe AccountLastContactScheduler.
 *
 * @author developer-agent
 * @date 2026-12-04
 */
public without sharing class AccountLastContactRebuilder
        implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    @SuppressWarnings('unused')
    public AccountLastContactRebuilder() {}

    public static String runOnce() {
        return Database.executeBatch(new AccountLastContactRebuilder(), DEFAULT_BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        return Database.getQueryLocator('SELECT Id FROM Account');
    }

    public void execute(Database.BatchableContext ctx, List<Account> scope) {
        Set<Id> ids = new Set<Id>();
        for (Account a : scope) {
            ids.add(a.Id);
        }
        AccountLastContactHandler.recompute(ids);
    }

    public void finish(Database.BatchableContext ctx) {}
}
