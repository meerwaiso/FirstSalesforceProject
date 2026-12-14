/**
 * [SCRUM-529] Account-Trigger: scores accounts on insert, recomputes on
 * relevant-field changes. House form 516/476/487: one trigger per concern,
 * handler owns the logic, exceptions caught at the LOWEST level (a save never
 * dies because of scoring). Relevant fields: Industry, Website, Phone, Street,
 * City, PostalCode, Country (old-vs-new on update). Coexists with
 * AccountLastContactEventTrigger / AccountLastContactTaskTrigger (different
 * concerns). Handler: AccountDataQualityHandler.
 */
trigger AccountDataQualityTrigger on Account (after insert, after update) {
    if (Trigger.isInsert) {
        AccountDataQualityHandler.handleAfterInsert(Trigger.new);
    } else if (Trigger.isUpdate) {
        AccountDataQualityHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}