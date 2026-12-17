/**
 * [SCRUM-537] Over-Budget-Uebergangs-Trigger (ADR-6).
 *
 * after update ONLY: benachrichtigt wird nur beim UEBERGANG in den Over-
 * Budget-Zustand (Kosten aendern sich UND Formel kippt false->true) — kein
 * Spam bei jedem Speichern, kein Uebergang bei insert (der Backfill deckt
 * Bestandskampagnen ab, ADR-6: ein einziger Benachrichtigungspfad).
 *
 * Der Handler enqueue den async Notifier (Task + E-Mail); der Trigger selbst
 * schreibt nichts. Das Rollup-Service-Update (nur Rollup-Felder) laeuft mit
 * unveraenderten Kosten durch diesen Trigger — der Relevanz-Filter im Handler
 * schliesst es aus, keine Rekursion.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
trigger CampaignOverBudgetTrigger on Campaign (after update) {
    CampaignOverBudgetHandler.onUpdate(Trigger.new, Trigger.oldMap);
}
