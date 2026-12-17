/**
 * [SCRUM-537] Queueable, der Over-Budget-Uebergange in den System-Kontext
 * traegt (ADR-6). Der Notifier erzeugt den Owner-Task und versendet die
 * Owner-E-Mail; beides async, damit der Trigger-Kontext kein Campaign-DML
 * und kein Messaging Limit im User-Kontext bekommt.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
public with sharing class CampaignOverBudgetNotifyJob implements Queueable {

    private final Set<Id> campaignIds;

    public CampaignOverBudgetNotifyJob(Set<Id> campaignIds) {
        this.campaignIds = campaignIds;
    }

    public static void enqueue(Set<Id> campaignIds) {
        if (campaignIds == null || campaignIds.isEmpty()) {
            return;
        }
        System.enqueueJob(new CampaignOverBudgetNotifyJob(campaignIds));
    }

    public void execute(QueueableContext context) {
        CampaignOverBudgetNotifier.notify(campaignIds);
    }
}
