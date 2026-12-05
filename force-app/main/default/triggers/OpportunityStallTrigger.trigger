/**
 * [SCRUM-505] Stall/warning reset on stage change — the WHOLE trigger.
 *
 * before update ONLY:
 *   StageName changed (forward OR backward) -> both flags false on the new
 *   record. The platform re-anchors LastStageChangeDate itself (measured:
 *   SCRUM477StageDaysReadTest T2/T3), days restart at 0 -> flags false by
 *   definition. Won/Lost transition IS a StageName change -> AC3 covered by
 *   the same branch.
 *
 * NO before insert logic on purpose (design §Apex-2): a fresh record has
 * CreatedDate = now -> days = 0 -> flags false by definition. The missing
 * branch is a decision, not an oversight.
 *
 * No extra DML, no recursion (house SCRUM-449 before-trigger rationale). The
 * service's own flag writes go through this trigger too, but StageName is
 * unchanged there -> no reset. In-memory field sets only: 0 SOQL, 0 DML.
 *
 * Cross-ticket contract: the two checkboxes are NOT members of SCRUM-449's
 * userEditedRecord() field list, so these writes cannot move its
 * Last_User_Change__c anchor — guarded by a regression test in
 * SCRUM505_StalledDealsTest (that contract was broken once before, 319/449).
 */
trigger OpportunityStallTrigger on Opportunity (before update) {
    for (Opportunity o : Trigger.new) {
        Opportunity was = Trigger.oldMap.get(o.Id);
        if (o.StageName != was.StageName) {
            o.Is_Stalled__c = false;
            o.Is_Early_Warning__c = false;
        }
    }
}
