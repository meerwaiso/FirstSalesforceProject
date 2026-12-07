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
    // RB-1: bei Delete ist Trigger.new NULL — cfgIds und incomingNullMax aus
    // Trigger.old bzw. leer befuellen (gemessen 2026-12-06: NPE bei JEDEM Band-Delete).
    List<Discount_Policy_Band__c> cfgRows = Trigger.isDelete ? Trigger.old : Trigger.new;
    for (Discount_Policy_Band__c b : cfgRows) {
        if (b.Config__c != null) { cfgIds.add(b.Config__c); }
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
    if (!Trigger.isDelete) { // RB-1: Trigger.new ist bei Delete NULL
        for (Discount_Policy_Band__c b : Trigger.new) {
            if (b.Band_Max_Amount__c == null) {
                incomingNullMax.put(b.Config__c, (incomingNullMax.containsKey(b.Config__c) ? incomingNullMax.get(b.Config__c) : 0) + 1);
            }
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
        // RB-1 (gemessen 2026-12-06, Architect): altes putAll(incomingNullMax) war toter Code
        // (bei Delete ist incomingNullMax leer, Trigger.new NULL). Delete-Zaehler zaehlt jetzt
        // die mitgelöschten Base-Bands aus Trigger.old; addError auf old blockiert (gemessen
        // 2026-12-06, EntryGuard-Probe: FIELD_CUSTOM_VALIDATION_EXCEPTION mit Guard-Text).
        for (Discount_Policy_Band__c b : Trigger.old) {
            if (b.Band_Max_Amount__c == null && b.Config__c != null) {
                leavingNullMax.put(b.Config__c, (leavingNullMax.containsKey(b.Config__c) ? leavingNullMax.get(b.Config__c) : 0) + 1);
            }
        }
    }

    // RB-1: Durchlauf-Sammlung je Kontext — bei Delete Trigger.old, sonst Trigger.new.
    // Die eff-Formel gilt unveraendert fuer alle drei Kontexte (bei Delete: incoming = 0).
    List<Discount_Policy_Band__c> rowsToCheck = Trigger.isDelete ? Trigger.old : Trigger.new;
    for (Discount_Policy_Band__c b : rowsToCheck) {
        Integer eff = (nullMaxExisting.containsKey(b.Config__c) ? nullMaxExisting.get(b.Config__c) : 0)
            - (leavingNullMax.containsKey(b.Config__c) ? leavingNullMax.get(b.Config__c) : 0)
            + (incomingNullMax.containsKey(b.Config__c) ? incomingNullMax.get(b.Config__c) : 0);
        if (eff <= 0) {
            b.addError('Every discount policy config must keep exactly one base band with an empty '
                + 'maximum amount (SCRUM-509): set the maximum empty on one band, or create a base band.');
        }
    }
}