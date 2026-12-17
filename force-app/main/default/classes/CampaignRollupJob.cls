/**
 * [SCRUM-537] Queueable, der einen deduplizierten Satz Kampagnen-Ids aus dem
 * Trigger-Kontext in den System-Kontext traegt (ADR-4). Ein Enqueue pro
 * Trigger-Kontext; der Recompute ist idempotent, ueberlappende Jobs aus
 * parallelen Triggern konvergieren statt zu sperren (Design
 * §Governor-Limits: „Konvergenz statt Sperre").
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public with sharing class CampaignRollupJob implements Queueable {

    private final Set<Id> campaignIds;

    public CampaignRollupJob(Set<Id> campaignIds) {
        this.campaignIds = campaignIds;
    }

    public static void enqueue(Set<Id> campaignIds) {
        if (campaignIds == null || campaignIds.isEmpty()) {
            return;
        }
        System.enqueueJob(new CampaignRollupJob(campaignIds));
    }

    public void execute(QueueableContext context) {
        CampaignRollupService.recalculate(campaignIds);
    }
}
