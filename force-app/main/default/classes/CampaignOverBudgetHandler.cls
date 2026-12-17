/**
 * [SCRUM-537] Erkennt den UEBERGANG in den Over-Budget-Zustand (after
 * update) und Neukampagnen, die schon ueber Budget angelegt werden (after
 * insert — User-Anweisung 2026-12-17), und gibt sie an den async Notifier
 * (ADR-6: Task + E-Mail, both async).
 *
 * Update-Relevanz: Actual_Costs__c oder Planned_Budget__c geaendert UND
 * !old.Over_Budget__c && new.Over_Budget__c — der Formelwert im
 * Trigger-Kontext ist die Single Source of Truth, keine parallele Logik.
 *
 * Insert-Relevanz: new.Over_Budget__c beim Insert true (Kampagne wird
 * schon ueber Budget angelegt). Der Formelwert ist im after-insert-
 * Kontext berechnet verfuegbar.
 *
 * Kein statischer hasFired-Guard (Haus-Lektion 530): der Rollup-Service
 * schreibt NUR Rollup-Felder, sein Campaign-Update laeuft mit unveraenderten
 * Kosten durch den Update-Filter — der schliesst es aus. Ein Guard waere
 * ueberfluessig und koennte fremde Firinge ohne Transition konsumieren.
 *
 * Rekursion: der Notifier laeuft async (andere Transaktion) und schreibt
 * Task/E-Mail, nie Campaign — das Rollup-Update kann nicht erneut hier
 * mit Kostenaenderung einlaufen.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public with sharing class CampaignOverBudgetHandler {

    public static void onInsert(List<Campaign> newCampaigns) {
        Set<Id> ids = new Set<Id>();
        for (Campaign c : newCampaigns) {
            if (c.Over_Budget__c) {
                ids.add(c.Id);
            }
        }
        if (!ids.isEmpty()) {
            CampaignOverBudgetNotifyJob.enqueue(ids);
        }
    }

    public static void onUpdate(List<Campaign> newCampaigns,
                                Map<Id, Campaign> oldMap) {
        Set<Id> ids = new Set<Id>();
        for (Campaign c : newCampaigns) {
            Campaign old = oldMap.get(c.Id);
            if (old == null) {
                continue;
            }
            Boolean costsRelevant = old.Actual_Costs__c != c.Actual_Costs__c
                    || old.Planned_Budget__c != c.Planned_Budget__c;
            Boolean transitionIntoOverBudget =
                    !old.Over_Budget__c && c.Over_Budget__c;
            if (costsRelevant && transitionIntoOverBudget) {
                ids.add(c.Id);
            }
        }
        if (!ids.isEmpty()) {
            CampaignOverBudgetNotifyJob.enqueue(ids);
        }
    }
}
