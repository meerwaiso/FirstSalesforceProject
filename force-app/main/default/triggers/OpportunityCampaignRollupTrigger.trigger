/**
 * [SCRUM-537] Opportunity->Kampagne-Rollup-Trigger (ADR-4/ADR-5).
 *
 * Events: after insert, update, delete, undelete. Attribution ueber
 * Opportunity.CampaignId = "Praemaere Quelle" des Deals (gemessen, kein
 * eigenes Feld noetig). Nur won-Deals zaehlen als Revenue — das filtert der
 * Service (IsWon = true), nicht der Trigger.
 *
 * Update-Relevanz: CampaignId (Umhaengen — alte UND neue Kampagne), IsWon
 * (won/lost) oder Amount (Umwertung).
 *
 * @author developer-agent
 * @date 2026-12-17
 */
trigger OpportunityCampaignRollupTrigger on Opportunity (
        after insert, after update, after delete, after undelete) {
    if (Trigger.isInsert) {
        CampaignRollupHandler.onOpportunityInsert(Trigger.new);
    } else if (Trigger.isUpdate) {
        CampaignRollupHandler.onOpportunityUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isDelete) {
        CampaignRollupHandler.onOpportunityDelete(Trigger.old);
    } else if (Trigger.isUndelete) {
        CampaignRollupHandler.onOpportunityUndelete(Trigger.new);
    }
}
