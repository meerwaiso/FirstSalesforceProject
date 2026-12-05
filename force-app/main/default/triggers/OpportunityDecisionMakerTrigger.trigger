/**
 * [SCRUM-506] Decision-maker gate + in-memory flag maintenance on Opportunity.
 *
 * before insert, before update — thin trigger, house 449/505 shape:
 *
 * GATE (ADR-3/ADR-7): rule loaded once per transaction (service, cached
 * static). No rule -> gate off. On INSERT and on UPDATE where the stage
 * changed: target stage open (closing is NEVER gated, AC10) AND
 * stageIndex(target) >= stageIndex(rule.Start_Stage__c) AND Amount >=
 * threshold AND the LIVE DM-OCR check finds none -> StageName.addError with
 * a German message stating WHY (above the configured threshold, rule applies
 * from the configured stage) and WHAT TO DO (link a contact with role
 * "Decision Maker" first, then change the stage again). A deal created
 * directly into a late stage is gated too — OCRs cannot exist for a deal
 * that is not saved yet, so the DM check is empty by definition on insert.
 *
 * PARTIAL-UPDATE SAFETY (house 459 family): an Apex/UI update may carry a
 * PARTIAL sObject — fields it did not set arrive null. Comparing nulls
 * against stored values would (a) mark every record "changed", (b) evaluate
 * the gate and the flags against Amount=null, and (c) wipe the Missing flag
 * on every flag-only system write (the recompute's fresh Id+flags sObjects —
 * exactly what recomputeScope/batch send). So the effective values fall back
 * to Trigger.oldMap for anything the DML sObject did not carry, and a
 * flag-only system write passes through untouched.
 *
 * FLAG MAINTENANCE (P1, in-memory only): records on insert, or whose effective
 * IsClosed/Amount/StageName changed, get the three flags recomputed by
 * assignment on Trigger.new. The DM fact comes from the SAME single SOQL the
 * gate uses (one query per invocation covers both, governor-limit design).
 * 0 DML, no recursion, no FLS need for the acting rep — before-context
 * assignment on Trigger.new is not DML (house 436-proven, shipped by 505).
 *
 * The gate reads LIVE OCR data, never the flags (ADR-5): the flag state may
 * lag by one async hop (P2 queueable), the gate must be correct at the
 * instant of the stage change.
 *
 * Not a validation rule (a VR cannot read the config object — house 442 and
 * the design ADR-3), not an after-trigger: all logic is in-memory.
 *
 * Cross-ticket contract: the three new fields are NOT members of SCRUM-449's
 * userEditedRecord() field list, so these writes cannot move its
 * Last_User_Change__c anchor — guarded by a regression test in
 * SCRUM506_DecisionMakerTest (that contract broke once before, 319/449).
 */
trigger OpportunityDecisionMakerTrigger on Opportunity (before insert, before update) {

    Decision_Maker_Rule__c rule = DecisionMakerService.loadRule();

    // ---- effective values + records whose flags must be recomputed (P1) --------
    Map<Id, Opportunity> effective = new Map<Id, Opportunity>();
    Set<Id> evalIds = new Set<Id>();
    if (Trigger.isUpdate) {
        for (Opportunity o : Trigger.new) {
            Opportunity was = Trigger.oldMap.get(o.Id);
            Opportunity eff = new Opportunity(
                Id = o.Id,
                IsClosed = o.IsClosed != null ? o.IsClosed : was.IsClosed,
                Amount = o.Amount != null ? o.Amount : was.Amount,
                StageName = o.StageName != null ? o.StageName : was.StageName
            );
            effective.put(o.Id, eff);
            if (eff.IsClosed != was.IsClosed || eff.Amount != was.Amount
                    || eff.StageName != was.StageName) {
                evalIds.add(o.Id);
            }
        }
    }
    // On INSERT evalIds stays empty: a fresh deal cannot have OCRs yet, and
    // dmContactNames(empty) performs no SOQL — the DM fact is empty by
    // definition, which is exactly what the insert gate must see (ADR-7).
    Map<Id, List<String>> dmNames = DecisionMakerService.dmContactNames(evalIds);

    // ---- gate: never gate closing; never gate below threshold/before start ----
    if (rule != null && rule.Amount_Threshold__c != null) {
        for (Opportunity o : Trigger.new) {
            Opportunity eff = Trigger.isInsert
                ? new Opportunity(
                    Id = o.Id, IsClosed = o.IsClosed, Amount = o.Amount,
                    StageName = o.StageName)
                : effective.get(o.Id);
            Boolean stageTransition = Trigger.isInsert
                || (o.StageName != null && o.StageName != Trigger.oldMap.get(o.Id).StageName);
            if (!stageTransition || eff.IsClosed) {
                continue;
            }
            if (eff.Amount == null || eff.Amount < rule.Amount_Threshold__c) {
                continue;
            }
            if (!DecisionMakerService.isLateStage(eff.StageName, rule.Start_Stage__c)) {
                continue;
            }
            Boolean hasDm = Trigger.isInsert
                ? false
                : (dmNames.containsKey(o.Id) && !dmNames.get(o.Id).isEmpty());
            if (!hasDm) {
                o.StageName.addError(gateMessage(o, rule));
            }
        }
    }

    // ---- P1 flag maintenance: in-memory assignment only, 0 DML ----------------
    for (Opportunity o : Trigger.new) {
        Opportunity eff = Trigger.isInsert
            ? new Opportunity(
                Id = o.Id, IsClosed = o.IsClosed, Amount = o.Amount,
                StageName = o.StageName,
                Has_Decision_Maker__c = o.Has_Decision_Maker__c,
                Decision_Maker_Names__c = o.Decision_Maker_Names__c,
                Is_Decision_Maker_Missing__c = o.Is_Decision_Maker_Missing__c)
            : effective.get(o.Id);
        if (eff == null) {
            continue; // partial update that changed nothing relevant — pass through
        }
        if (Trigger.isInsert || evalIds.contains(o.Id)) {
            eff.Has_Decision_Maker__c = o.Has_Decision_Maker__c;
            eff.Decision_Maker_Names__c = o.Decision_Maker_Names__c;
            eff.Is_Decision_Maker_Missing__c = o.Is_Decision_Maker_Missing__c;
            DecisionMakerService.evaluate(eff, rule, dmNames);
            o.Has_Decision_Maker__c = eff.Has_Decision_Maker__c;
            o.Decision_Maker_Names__c = eff.Decision_Maker_Names__c;
            o.Is_Decision_Maker_Missing__c = eff.Is_Decision_Maker_Missing__c;
        }
    }
}