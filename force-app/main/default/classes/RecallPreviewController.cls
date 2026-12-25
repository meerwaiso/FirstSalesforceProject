/**
 * SCRUM-564 Product Recall AC3: scope preview BEFORE the recall starts —
 * "they want to see how many devices and how many customers are affected,
 * because a typing mistake in the serial numbers can quickly turn 40
 * customers into 4,000".
 *
 * Same scope filter as the generation (RecallScopeService.matchesScope),
 * so the preview number IS the generation number. Read-only; OWD Public
 * Read Only covers the access.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public with sharing class RecallPreviewController {

    @AuraEnabled
    public static RecallScopeService.Preview preview(Id recallId) {
        Recall__c recall = [
            SELECT Id, Name, Product__c, Serial_From__c, Serial_To__c,
                   Delivery_From__c, Delivery_To__c, Severity__c, Status__c
            FROM Recall__c
            WHERE Id = :recallId
            LIMIT 1
        ];
        return RecallScopeService.preview(recall);
    }
}
