/**
 * [SCRUM-507] CommissionConfigKeyTriggers — fill the duplicate tokens of the two
 * configuration objects.
 *
 * WHY THESE EXIST AT ALL: the design specifies Unique_Key__c as a FORMULA field
 * with External ID + Unique. The platform rejects that combination — "Can not
 * specify unique for CustomFields that have a formula" (measured 2026-12-05,
 * validate 0AfWU00000dhpGv0AI). The tokens are therefore plain Text fields, and
 * something has to compute them. Sales Operations maintains these rows through
 * the UI and must not have to fill a key by hand, so a before-insert trigger
 * does it — the house pattern for an Apex-maintained unique token is
 * OpenOpportunityHistory__c.History_Key__c.
 *
 * Two triggers, one per object, because Salesforce allows only one trigger per
 * object per event and both objects need the same before-insert/before-update
 * shape. The shared logic lives in CommissionConfigKeyHandler.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
trigger RepQuarterlyTargetKeyTrigger on Rep_Quarterly_Target__c(
  before insert,
  before update
) {
  CommissionConfigKeyHandler.fillTargetKeys(Trigger.new);
}
