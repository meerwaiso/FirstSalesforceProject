/**
 * [SCRUM-527] ForecastRebuilder — Vollkorrektur der Prognose (house-Muster
 * CaseOpenCountRebuilder, SCRUM-367): alle AKTIVEN User x 8 Scope-Quartale,
 * idempotent (Upsert ueber Unique_Key__c), per Custom Button
 * (sforce.apex.execute) und anonym Apex startbar.
 *
 * Erstbefüllung nach Deploy + Heilung nach manuellen Datenpfuschen. Ein
 * eigener Run-Log-Zeile pro Lauf entfaellt bewusst (Design: "scope-haltend")
 * — der Batch-Status ist in Setup > Apex Jobs sichtbar.
 *
 * without sharing: die Vollkorrektur muss ALLE User heilen, unabhaengig vom
 * Sharing des Starters; Systemwrites umgehen FLS (house-Doku SCRUM-365/367).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
global without sharing class ForecastRebuilder
        implements Database.Batchable<sObject> {

    /** Batch-Groesse (User pro Chunk), Design: 200. */
    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /**
     * No-Code-Ausloeser (Custom Button, sforce.apex.execute).
     * @return die Batch-Job-Id (String, 18-stellig)
     */
    global static String startRebuild() {
        // SalesOps-Fähigkeit als Guard: der Rebuilder läuft synchron im
        // Klicker-Kontext (sforce.apex.execute) — ohne PS trifft der
        // Recompute die FLS-Mauer auf den Forecast-Feldern.
        if (!ForecastGuard.canCorrectFrozen()) {
            return 'Nur Sales Ops duerfen den Rebuild starten (FLS-Check).';
        }
        return Database.executeBatch(new ForecastRebuilder(), DEFAULT_BATCH_SIZE);
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        // ALLE aktiven User — KEIN Opportunity-Filter: auch User ohne Deals
        // bekommen ihre 8 Quartale mit 0-Werten (PO: "for every sales rep and
        // every quarter ... three figures"). Inactive User werden nicht
        // gerechnet; ihre Zeilen heilt der Rebuild nicht (bewusst — Abgang).
        return Database.getQueryLocator(
                'SELECT Id FROM User WHERE IsActive = true');
    }

    public void execute(Database.BatchableContext ctx, List<sObject> scope) {
        Set<Id> ids = new Set<Id>();
        for (sObject s : scope) {
            ids.add(s.Id);
        }
        ForecastRecalcService.recompute(ids);
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug(LoggingLevel.INFO,
                'SCRUM-527 ForecastRebuilder: Vollkorrektur abgeschlossen');
    }
}