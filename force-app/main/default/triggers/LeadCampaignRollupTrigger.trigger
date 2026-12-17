/**
 * [SCRUM-537] Lead->Kampagne-Rollup-Trigger (ADR-3/ADR-4).
 *
 * Events: after insert, update, delete, undelete. Der Handler sammelt die
 * betroffenen Kampagnen-Ids und reiht einen async Job ein — kein Campaign-
 * DML im Trigger-Kontext (Sales-Reps editieren Leads/Deals ohne Sicht auf
 * die ROI-Felder; Haus-Lektion 459/505).
 *
 * Update-Relevanz: Campaign__c (Umhaengen — alte UND neue Kampagne) oder
 * IsConverted (Konvertierung). Reine Feld-Aenderungen ausserhalb davon
 * rechen neither count noch summe neu.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
trigger LeadCampaignRollupTrigger on Lead (
        after insert, after update, after delete, after undelete) {
    if (Trigger.isInsert) {
        CampaignRollupHandler.onLeadInsert(Trigger.new);
    } else if (Trigger.isUpdate) {
        CampaignRollupHandler.onLeadUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isDelete) {
        CampaignRollupHandler.onLeadDelete(Trigger.old);
    } else if (Trigger.isUndelete) {
        CampaignRollupHandler.onLeadUndelete(Trigger.new);
    }
}
