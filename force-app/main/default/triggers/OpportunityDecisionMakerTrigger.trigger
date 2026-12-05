/**
 * [SCRUM-506] Decision-maker gate + in-memory flag maintenance on Opportunity.
 *
 * before insert, before update — thin trigger, house 449/505 shape:
 *
 * GATE (ADR-3/ADR-7): rule loaded once per transaction (service, cached
 * static). No rule -> gate off. On INSERT and on UPDATE where the stage
 * changed: stageIndex(target) >= stageIndex(rule.Start_Stage__c) AND Amount >=
 * threshold AND the LIVE DM-OCR check finds none -> StageName.addError with a
 * German message stating WHY (above the configured threshold, rule applies
 * from the configured stage) and WHAT TO DO (link a contact with role
 * "Decision Maker" first, then change the stage again). Closing is NEVER
 * gated: isLateStage() excludes Closed Won/Lost, so a move into a closed
 * stage is by definition not late (AC10). A deal created directly into a
 * late stage is gated too — OCRs cannot exist for a deal that is not saved
 * yet, so the DM check is empty by definition on insert (ADR-7).
 *
 * PARTIAL-UPDATE SAFETY (house 459 family): an Apex/UI update may carry a
 * PARTIAL sObject — fields it did not set arrive null, and Opportunity.IsClosed
 * is NOT writeable in Apex at all (validator: "Field is not writeable",
 * measured 2026-12-05), so no synthetic record is built. The effective values
 * fall back to Trigger.oldMap for anything the DML sObject did not carry; a
 * flag-only system write (the recompute's fresh Id+flags sObjects) then sees
 * no relevant change and passes through untouched instead of re-evaluating
 * against Amount=null and wiping the Missing flag.
 *
 * FLAG MAINTENANCE (P1, in-memory only): records on insert, or whose effective
 * IsClosed/Amount/StageName changed, get the three flags recomputed via
 * DecisionMakerService.computeFlags (plain values, no sObject) and assigned
 * on Trigger.new. The DM fact comes from the SAME single SOQL the gate uses
 * (one query per invocation covers both, governor-limit design). 0 DML, no
 * recursion, no FLS need for the acting rep — before-context assignment on
 * Trigger.new is not DML (house 436-proven, shipped by 505).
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
    Set<Id> evalIds = new Set<Id>();
    if (Trigger.isUpdate) {
        for (Opportunity o : Trigger.new) {
            Opportunity was = Trigger.oldMap.get(o.Id);
            Boolean effClosed = o.IsClosed != null ? o.IsClosed : was.IsClosed;
            Decimal effAmount = o.Amount != null ? o.Amount : was.Amount;
            String effStage = o.StageName != null ? o.StageName : was.StageName;
            if (effClosed != was.IsClosed || effAmount != was.Amount
                    || effStage != was.StageName) {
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
            Boolean stageTransition;
            String effStage;
            Decimal effAmount;
            if (Trigger.isInsert) {
                stageTransition = true;
                effStage = o.StageName;
                effAmount = o.Amount;
            } else {
                Opportunity was = Trigger.oldMap.get(o.Id);
                stageTransition = o.StageName != null && o.StageName != was.StageName;
                effStage = o.StageName != null ? o.StageName : was.StageName;
                effAmount = o.Amount != null ? o.Amount : was.Amount;
            }
            if (!stageTransition) {
                continue;
            }
            if (effAmount == null || effAmount < rule.Amount_Threshold__c) {
                continue;
            }
            if (!DecisionMakerService.isLateStage(effStage, rule.Start_Stage__c)) {
                continue;
            }
            Boolean hasDm = Trigger.isInsert
                ? false
                : (dmNames.containsKey(o.Id) && !dmNames.get(o.Id).isEmpty());
            if (!hasDm) {
                o.StageName.addError(
                    'Die Decision-Maker-Regel blockiert diesen Stagenwechsel: Die Chance '
                    + 'liegt ab dem konfigurierten Schwellwert (' + rule.Amount_Threshold__c
                    + ') und die Regel gilt ab Stage "' + rule.Start_Stage__c
                    + '". Stage "' + o.StageName + '" ist eine späte Stage. Bitte zuerst '
                    + 'einen Kontakt mit der Rolle "Decision Maker" auf dieser Chance '
                    + 'erfassen (Kontakt-Relation der Chance, Rolle "Decision Maker") und '
                    + 'den Stagenwechsel anschließend erneut ausführen.');
            }
        }
    }

    // ---- P1 flag maintenance: in-memory assignment only, 0 DML ----------------
    for (Opportunity o : Trigger.new) {
        Boolean evalRecord = Trigger.isInsert || evalIds.contains(o.Id);
        if (!evalRecord) {
            continue; // partial update that changed nothing relevant — pass through
        }
        Boolean effClosed;
        Decimal effAmount;
        if (Trigger.isInsert) {
            effAmount = o.Amount;
            // IsClosed is not writeable in Apex; on insert the platform derives
            // it from the stage — fall back to the stage when not yet set.
            effClosed = o.IsClosed != null ? o.IsClosed
                : (o.StageName == 'Closed Won' || o.StageName == 'Closed Lost');
        } else {
            Opportunity was = Trigger.oldMap.get(o.Id);
            effClosed = o.IsClosed != null ? o.IsClosed : was.IsClosed;
            effAmount = o.Amount != null ? o.Amount : was.Amount;
        }
        DecisionMakerService.FlagResult f = DecisionMakerService.computeFlags(
            effClosed, effAmount, dmNames.get(o.Id), rule);
        o.Has_Decision_Maker__c = f.has;
        o.Decision_Maker_Names__c = f.names;
        o.Is_Decision_Maker_Missing__c = f.missing;
    }
}