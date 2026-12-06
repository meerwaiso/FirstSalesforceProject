/**
 * [SCRUM-507] see RepQuarterlyTargetKeyTrigger — same reason, rate object.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
trigger CommissionRateKeyTrigger on Commission_Rate__c(
  before insert,
  before update
) {
  CommissionConfigKeyHandler.fillRateKeys(Trigger.new);
}
