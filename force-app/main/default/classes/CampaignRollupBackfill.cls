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
        // SYSTEM_MODE (SCRUM-521 ADR-3): ab API 67.0 laeuft der Batch im
        // User Mode des Startenden — der QueryLocator muss system-weit
        // laufen. Haus-Form DecisionMakerBackfillBatch: AccessLevel als
        // ZWEI-Argument-Overload, SOQL ohne WITH-Klausel — 'WITH SYSTEM_
        // MODE' IM Query + AccessLevel-Parameter kollidiert zur Laufzeit
        // ('Cannot use the WITH AccessLevel clause in dynamic queries
        // that also specify an access level', Validate 0AfWU00000e1bWL0AY).
        return Database.getQueryLocator(
            [SELECT Id, Name, BudgetedCost, ActualCost,
                    Planned_Budget__c, Actual_Costs__c
             FROM Campaign],
            AccessLevel.SYSTEM_MODE);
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
            // feuert CampaignOverBudgetTrigger -> Uebergangs-Benachrichtigung.
            // SYSTEM_MODE: der Startende des Backfills braucht keine
            // Edit-FLS auf die Kosten-Felder (SCRUM-521 ADR-3).
            Database.update(toCopy, false, AccessLevel.SYSTEM_MODE);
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
        List<Campaign> existing =
            [SELECT Id FROM Campaign WITH SYSTEM_MODE LIMIT 1];
        if (existing.isEmpty()) {
            return null;
        }
        return Database.executeBatch(new CampaignRollupBackfill(), CHUNK_SIZE);
    }
}
