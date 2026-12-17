/**
 * [SCRUM-537] Over-Budget-Benachrichtigungs-Trigger (ADR-6).
 *
 * after update: benachrichtigt wird beim UEBERGANG in den Over-Budget-
 * Zustand (Kosten aendern sich UND Formel kippt false->true) — kein Spam
 * bei jedem Speichern.
 *
 * after insert (User-Anweisung 2026-12-17): wird eine Kampagne schon UEBER
 * Budget angelegt (Planned_Budget__c/Actual_Costs__c beim Insert gesetzt),
 * bekommt der Owner ebenfalls die Benachrichtigung — kein Uebergang im
 * Update-Sinn, aber der selbe schadhafte Zustand ab Sekunde 1.
 *
 * Der Handler enqueue den async Notifier (Task + E-Mail); der Trigger selbst
 * schreibt nichts. Das Rollup-Service-Update (nur Rollup-Felder) laeuft mit
 * unveraenderten Kosten durch den Update-Filter — keine Rekursion.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
trigger CampaignOverBudgetTrigger on Campaign (after insert, after update) {
    if (Trigger.isInsert) {
        CampaignOverBudgetHandler.onInsert(Trigger.new);
    }
    if (Trigger.isUpdate) {
        CampaignOverBudgetHandler.onUpdate(Trigger.new, Trigger.oldMap);
    }
}
