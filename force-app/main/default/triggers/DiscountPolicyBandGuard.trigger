/**
 * [SCRUM-509] DiscountPolicyBandGuard — Base-Band-Invariante (ADR-3, offener Punkt O-4).
 *
 * Jeder Konfiguration muss nach jedem Save mindestens ein Band mit leerem Max (Base-Band,
 * unbegrenzt) gehören — sonst fiele eine Chance ohne passendes Band konservativ auf
 * "Manager-Freigabe erforderlich" zurück, statt nach Band-Schwellen zu entscheiden.
 * Insert/Update/Delete werden gegen die Invariante geprüft.
 */
trigger DiscountPolicyBandGuard on Discount_Policy_Band__c (before insert, before update, before delete, after insert, after update, after delete) {
    if (Trigger.isAfter) { DiscountApprovalService.resetCaches(); return; } // AC4: Band-Aenderung wirkt sofort
    Set<Id> cfgIds = new Set<Id>();
    for (Discount_Policy_Band__c b : Trigger.new) {
        if (b.Config__c != null) { cfgIds.add(b.Config__c); }
    }
    if (Trigger.isDelete) {
        for (Discount_Policy_Band__c b : Trigger.old) {
            if (b.Config__c != null) { cfgIds.add(b.Config__c); }
        }
    }
    if (cfgIds.isEmpty()) { return; }
    List<Id> cfgIdList = new List<Id>(cfgIds); // SCRUM-488: IN :Set wirft tmpVar1 in Testklassen

    Map<Id, Integer> nullMaxExisting = new Map<Id, Integer>();
    for (AggregateResult ar : [SELECT Config__c, COUNT(Id) c FROM Discount_Policy_Band__c
                               WHERE Band_Max_Amount__c = null AND Config__c IN :cfgIdList
                               GROUP BY Config__c]) {
        nullMaxExisting.put((Id) ar.get('Config__c'), (Integer) ar.get('c'));
    }

    Map<Id, Integer> incomingNullMax = new Map<Id, Integer>();
    for (Discount_Policy_Band__c b : Trigger.new) {
        if (b.Band_Max_Amount__c == null) {
            incomingNullMax.put(b.Config__c, (incomingNullMax.containsKey(b.Config__c) ? incomingNullMax.get(b.Config__c) : 0) + 1);
        }
    }
    // bei Update/Delete: Self aus dem Bestand herausrechnen, wenn die eigene Zeile das Base-Band war
    Map<Id, Integer> leavingNullMax = new Map<Id, Integer>();
    if (Trigger.isUpdate) {
        for (Discount_Policy_Band__c b : Trigger.old) {
            if (b.Band_Max_Amount__c == null) {
                leavingNullMax.put(b.Config__c, (leavingNullMax.containsKey(b.Config__c) ? leavingNullMax.get(b.Config__c) : 0) + 1);
            }
        }
    }
    if (Trigger.isDelete) {
        leavingNullMax.putAll(incomingNullMax);
    }

    for (Discount_Policy_Band__c b : Trigger.new) {
        Integer eff = (nullMaxExisting.containsKey(b.Config__c) ? nullMaxExisting.get(b.Config__c) : 0)
            - (leavingNullMax.containsKey(b.Config__c) ? leavingNullMax.get(b.Config__c) : 0)
            + (incomingNullMax.containsKey(b.Config__c) ? incomingNullMax.get(b.Config__c) : 0);
        if (eff <= 0) {
            b.addError('Every discount policy config must keep exactly one base band with an empty '
                + 'maximum amount (SCRUM-509): set the maximum empty on one band, or create a base band.');
        }
    }
}