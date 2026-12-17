/**
 * [SCRUM-537] Einmal-Backfill zum Go-Live (AC "Bestandskampagnen zeigen
 * Zahlen sofort", Org-Schritt S2/S3 — Lauf per `sf apex run`, NICHT per
 * Deploy):
 *
 *  (a) kopiert BudgetedCost -> Planned_Budget__c und ActualCost ->
 *      Actual_Costs__c NUR wo das Custom-Feld null ist (Idempotenz: zweiter
 *      Lauf kopiert nichts -> kein Uebergang -> keine Doppel-Benachrichti-
 *      gung);
 *  (b) Vollrecompute der Rollup-Felder ueber CampaignRollupService fuer den
 *      Batch (eigene Transaktion pro Chunk, Aggregat-SOQLs — kein Limit-
 *      konflikkt).
 *
 * Der Over-Budget-Uebergang aus (a) feuert CampaignOverBudgetTrigger auto-
 * matisch -> Benachrichtigung fuer Bestandskampagnen ohne separaten Pfad
 * (ADR-6, ein einziger Benachrichtigungspfad, keine Doppel-Mail aus finish).
 *
 * processChunk ist die testbare Naht (Haus SCRUM-495): der Test ruft sie
 * mit Fixture-Scope auf, ohne den Org-Bestand und ohne QueryLocator.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public without sharing class CampaignRollupBackfill
        implements Database.Batchable<SObject> {

    public static final Integer CHUNK_SIZE = 200;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            [SELECT Id, Name, BudgetedCost, ActualCost,
                    Planned_Budget__c, Actual_Costs__c
             FROM Campaign]);
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        List<Campaign> chunk = new List<Campaign>();
        for (SObject s : scope) {
            chunk.add((Campaign) s);
        }
        processChunk(chunk);
    }

    public void finish(Database.BatchableContext bc) {
        // Keine Nachverarbeitung: die Uebergangs-Benachrichtigung ist pro
        // Chunk schon eingereiht (ADR-6).
    }

    /**
     * (a) Kosten-Kopie nur wo null + (b) Rollup-Recompute fuer den Chunk.
     * Testbar ohne Batch-/QueryLocator-Mechanik (Haus SCRUM-495 processChunk).
     */
    @TestVisible
    public static void processChunk(List<Campaign> chunk) {
        List<Campaign> toCopy = new List<Campaign>();
        for (Campaign c : chunk) {
            Boolean dirty = false;
            if (c.Planned_Budget__c == null && c.BudgetedCost != null) {
                c.Planned_Budget__c = c.BudgetedCost;
                dirty = true;
            }
            if (c.Actual_Costs__c == null && c.ActualCost != null) {
                c.Actual_Costs__c = c.ActualCost;
                dirty = true;
            }
            if (dirty) {
                toCopy.add(c);
            }
        }
        if (!toCopy.isEmpty()) {
            // feuert CampaignOverBudgetTrigger -> Uebergangs-Benachrichtigung
            update toCopy;
        }

        Set<Id> ids = new Set<Id>();
        for (Campaign c : chunk) {
            ids.add(c.Id);
        }
        CampaignRollupService.recalculate(ids);
    }

    /**
     * Org-/Release-Schritt (S2 Test-Org, S3 Prod): einmaliger Aufruf via
     * `sf apex run`. Gibt die Batch-Id zurueck oder null, wenn ueberhaupt
     * keine Kampagnen existieren (Haus-Form AccountLastContactRebuilder/
     * CommissionStatementRebuilder: public static String runOnce()).
     */
    public static String runOnce() {
        List<Campaign> existing = [SELECT Id FROM Campaign LIMIT 1];
        if (existing.isEmpty()) {
            return null;
        }
        return Database.executeBatch(new CampaignRollupBackfill(), CHUNK_SIZE);
    }
}
