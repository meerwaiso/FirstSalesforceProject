/**
 * [SCRUM-509] DiscountDelegationGuard — Integrität der Vertretungen (AC5/AC6).
 *
 * Stand-in != Delegator (sonst würde die Selbstfreigabe-Garde über die Vertretung ausgehebelt),
 * Ende >= Start, und nur der Delegator selbst oder Sales Ops (PS SCRUM509_DiscountApproval_SalesOps,
 * modifyAllRecords) darf ändern/löschen. Ketten-Delegation ist out of scope (O-6).
 */
trigger DiscountDelegationGuard on Discount_Delegation__c (before insert, before update, before delete) {
    Boolean isSalesOps = false;
    List<PermissionSet> opsPs = [SELECT Id FROM PermissionSet
                                 WHERE Name = 'SCRUM509_DiscountApproval_SalesOps' LIMIT 1];
    if (!opsPs.isEmpty()) {
        for (PermissionSetAssignment psa : [SELECT Id FROM PermissionSetAssignment
                                            WHERE AssigneeId = :UserInfo.getUserId()
                                              AND PermissionSetId = :opsPs[0].Id LIMIT 1]) {
            isSalesOps = true;
        }
    }
    if (Trigger.isDelete) {
        // RB-1 (gemessen 2026-12-06, Architect): Trigger.new ist im before-delete-Kontext NULL —
        // die alte Schleife crashte mit NPE bei JEDEM Delete (error=null, leerer Fehler-Text)
        // statt den Berechtigungs-Check zu fahren. addError auf Trigger.old blockiert den
        // Delete (gemessen 2026-12-06, EntryGuard-Probe: FIELD_CUSTOM_VALIDATION_EXCEPTION
        // mit Guard-Text statt Crash). Feld-Validierungen liefen beim Insert schon.
        for (Discount_Delegation__c d : Trigger.old) {
            if (!isSalesOps && d.Delegator__c != UserInfo.getUserId()) {
                d.addError('Only the delegator or Sales Ops may change or delete a delegation (SCRUM-509 AC6).');
            }
        }
        return;
    }
    for (Discount_Delegation__c d : Trigger.new) {
        if (d.Delegator__c == null || d.Stand_In__c == null) {
            d.addError('Delegator and Stand In are both required (SCRUM-509 AC6); '
                + 'the platform does not allow a required User lookup, the guard enforces it.');
        }
        if (d.Stand_In__c != null && d.Stand_In__c == d.Delegator__c) {
            d.addError('A stand-in cannot be the delegator (SCRUM-509 AC5): '
                + 'the delegation would allow self-approval.');
        }
        if (d.Start_Date__c != null && d.End_Date__c != null && d.End_Date__c < d.Start_Date__c) {
            d.addError('The delegation end date must not be before the start date (SCRUM-509 AC6).');
        }
        if (!Trigger.isInsert && !isSalesOps && d.Delegator__c != UserInfo.getUserId()) {
            d.addError('Only the delegator or Sales Ops may change or delete a delegation (SCRUM-509 AC6).');
        }
    }
}