/**
 * [SCRUM-506] DecisionMakerService — the ONLY place the decision-maker rules live.
 *
 * Rule contract (docs/SCRUM-506-design.md §Data model + §Components-6):
 *   decision maker = at least ONE OpportunityContactRole with Role in DM_ROLES
 *                    (the literal active picklist value "Decision Maker";
 *                    "Economic Decision Maker" is a DISTINCT value and does not
 *                    count — Q2-scope change would touch DM_ROLES only).
 *   has            = open deal AND >= 1 DM OCR (threshold-independent, AC1).
 *   names          = ALL DM contact names, sorted, joined "; ", truncated 255
 *                    (AC1 "who"); blank on closed deals (AC10).
 *   missing        = open AND Amount >= rule.Amount_Threshold__c AND !has
 *                    (AC6 mark AND AC7 report filter in one flag; null Amount =
 *                    below threshold; no rule record -> false).
 *   gate           = moving INTO (insert or stage change) a stage at/above
 *                    rule.Start_Stage__c (process order, Closed excluded) with
 *                    Amount >= threshold and NO live DM OCR -> blocked (AC2).
 *                    The gate reads LIVE OCRs, never the flags (ADR-5).
 *   closed         -> all three flags false/blank, never gated (AC10).
 *
 * Bulkification: loadRule() = 1 SOQL, static-cached per transaction;
 * dmContactNames() = 1 SOQL with IN :ids, never in a loop; recompute*() =
 * 2 SOQL + chunked DML (house DML_CHUNK_SIZE = 2000). Every DML writes FRESH
 * sObjects carrying Id + the three flags only (house SCRUM-459: `update`
 * rewrites every cached field, one may be unwritable).
 *
 * without sharing: the queueable and backfill paths must see every record
 * organisation-wide, independent of the running user's sharing (house
 * rationale SCRUM-449/505).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class DecisionMakerService {

    @TestVisible private static final Integer DML_CHUNK_SIZE = 2000;

    // The single place the Q2-scope (Economic Decision Maker) would change.
    @TestVisible private static final Set<String> DM_ROLES =
        new Set<String>{ 'Decision Maker' };

    /** True for the roles that count as a recorded decision maker (Q1/Q2). */
    public static Boolean isDmRole(String role) {
        return role != null && DM_ROLES.contains(role);
    }

    private static final String CLOSED_WON = 'Closed Won';
    private static final String CLOSED_LOST = 'Closed Lost';

    // ---- Config record: one SOQL, cached per transaction ---------------------
    @TestVisible private static Decision_Maker_Rule__c cachedRule;
    @TestVisible private static Boolean ruleLoaded = false;

    public static Decision_Maker_Rule__c loadRule() {
        if (!ruleLoaded) {
            // List query, NOT a single-SObject assignment: zero rows throws
            // "List has no rows for assignment to SObject" (measured — the
            // no-rule state is a legal state, the gate must run with it).
            // WITH SYSTEM_MODE (measured 2026-12-05, validate 0AfWU00000dhdFl0AI
            // + Apex Developer Guide): from API 67.0 Apex runs in USER context
            // by default — FLS is enforced. The gate calls loadRule() in EVERY
            // user's context; without system mode a user without the Read PS
            // would get a QueryException and could not save Opportunities at
            // all. The rule is system policy, not user data.
            List<Decision_Maker_Rule__c> rules = [
                SELECT Id, Amount_Threshold__c, Start_Stage__c
                FROM Decision_Maker_Rule__c WITH SYSTEM_MODE
                LIMIT 1
            ];
            cachedRule = rules.isEmpty() ? null : rules[0];
            ruleLoaded = true;
        }
        return cachedRule;
    }

    @TestVisible public static void clearCache() {
        cachedRule = null;
        ruleLoaded = false;
        stageOrderCache = null;
        enqueueCalls = 0;
    }

    // ---- DM OCR facts: one SOQL, never in a loop ------------------------------
    /**
     * @return Map<OpportunityId, sorted Contact names> of the DM-role OCRs;
     *         deals without a DM OCR are ABSENT from the map.
     */
    public static Map<Id, List<String>> dmContactNames(Set<Id> oppIds) {
        Map<Id, List<String>> result = new Map<Id, List<String>>();
        if (oppIds == null || oppIds.isEmpty()) {
            return result;
        }
        // WITH SYSTEM_MODE (AFTER the WHERE clause — the compiler rejects it
        // before WHERE, measured; grammar probe 2026-12-05): the DM contact
        // may sit outside the running user's sharing/FLS; the indicator flags
        // are system-maintained (ADR-6 intent, explicit since API 67 defaults
        // to user context).
        for (OpportunityContactRole ocr : [
                SELECT OpportunityId, Contact.Name
                FROM OpportunityContactRole
                WHERE OpportunityId IN :oppIds AND Role IN :DM_ROLES
                WITH SYSTEM_MODE]) {
            if (!result.containsKey(ocr.OpportunityId)) {
                result.put(ocr.OpportunityId, new List<String>());
            }
            result.get(ocr.OpportunityId).add(ocr.Contact.Name);
        }
        for (Id oppId : result.keySet()) {
            result.get(oppId).sort();
        }
        return result;
    }

    /** Sorted names joined "; ", truncated at the field length (255). */
    public static String namesText(List<String> names) {
        if (names == null || names.isEmpty()) {
            return '';
        }
        String joined = String.join(names, '; ');
        return joined.length() > 255 ? joined.left(255) : joined;
    }

    // ---- Pure rule evaluation over records already in hand --------------------
    /**
     * The three computed flag values for one record.
     */
    public class FlagResult {
        @TestVisible public Boolean has;
        @TestVisible public String names;
        @TestVisible public Boolean missing;
    }

    /**
     * Computes the three flags from plain values — NO synthetic Opportunity
     * sObject: Opportunity.IsClosed is NOT writeable in Apex (validator:
     * "Field is not writeable", measured 2026-12-05), so the trigger passes
     * effective values (partial-update fallback to Trigger.oldMap) instead of
     * building a record.
     */
    public static FlagResult computeFlags(Boolean isClosed, Decimal amount,
                                          List<String> dmNames,
                                          Decision_Maker_Rule__c rule) {
        FlagResult f = new FlagResult();
        Boolean hasDm = !isClosed && dmNames != null && !dmNames.isEmpty();
        f.has = hasDm;
        // null, NOT '': the platform stores a cleared text field as null
        // (measured T5: assigning '' reads back null) — comparing against ''
        // would mark every record dirty on every recompute (idempotency).
        f.names = hasDm ? namesText(dmNames) : null;
        Boolean missing = false;
        if (!isClosed && rule != null && amount != null
                && rule.Amount_Threshold__c != null) {
            missing = amount >= rule.Amount_Threshold__c && !hasDm;
        }
        f.missing = missing;
        return f;
    }

    // ---- Stage order (describe = process order, measured 2026-12-05) ----------
    @TestVisible private static Map<String, Integer> stageOrderCache;

    private static Map<String, Integer> stageOrder() {
        if (stageOrderCache == null) {
            stageOrderCache = new Map<String, Integer>();
            Integer i = 0;
            for (Schema.PicklistEntry e :
                    Opportunity.StageName.getDescribe().getPicklistValues()) {
                stageOrderCache.put(e.getValue(), i);
                i++;
            }
        }
        return stageOrderCache;
    }

    /**
     * True when `stage` sits at or above `startStage` in the process order.
     * Closed Won/Lost are NEVER late (AC10: closing is not gated); an unknown
     * stage or start value (stage removed from the org later) -> false,
     * graceful "not evaluated" (505 precedent).
     */
    public static Boolean isLateStage(String stage, String startStage) {
        if (stage == null || startStage == null) {
            return false;
        }
        if (stage == CLOSED_WON || stage == CLOSED_LOST) {
            return false;
        }
        Map<String, Integer> order = stageOrder();
        Integer stageIdx = order.get(stage);
        Integer startIdx = order.get(startStage);
        if (stageIdx == null || startIdx == null) {
            return false;
        }
        return stageIdx >= startIdx;
    }

    // ---- P2 wiring: the OCR trigger enqueues ONE job ---------------------------
    @TestVisible private static Integer enqueueCalls = 0;

    public static void enqueueRecompute(Set<Id> oppIds) {
        if (oppIds == null || oppIds.isEmpty()) {
            return;
        }
        enqueueCalls++;
        System.enqueueJob(new DecisionMakerRecomputeQueueable(oppIds));
    }

    // ---- Recompute paths (P2 job body, P3 config trigger, P4 batch) ------------
    private static final String OPP_QUERY =
        'SELECT Id, StageName, IsClosed, Amount, '
        + 'Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c '
        + 'FROM Opportunity WHERE ';

    /**
     * Recomputes the given deals (queueable job body, P2).
     * @return number of records saved
     */
    public static Integer recomputeForOppIds(Set<Id> oppIds) {
        if (oppIds == null || oppIds.isEmpty()) {
            return 0;
        }
        List<Opportunity> opps = Database.query(
            OPP_QUERY + 'Id IN :oppIds', AccessLevel.SYSTEM_MODE);
        return recomputeScope(opps);
    }

    /**
     * Recomputes EVERY open deal — P3 (config trigger: threshold/stage change
     * applies immediately, AC5) and P4 (one-shot backfill batch, AC9).
     * @return number of records saved
     */
    public static Integer recomputeAllOpen() {
        List<Opportunity> open = Database.query(
            OPP_QUERY + 'IsClosed = false', AccessLevel.SYSTEM_MODE);
        return recomputeScope(open);
    }

    /**
     * Evaluates the scope and saves only the records whose flags changed, as
     * fresh sObjects carrying Id + the three flags (house SCRUM-459).
     * 1 SOQL for the DM OCRs + 1 cached config read, chunked DML (house 459).
     * @return number of records saved
     */
    public static Integer recomputeScope(List<Opportunity> scope) {
        if (scope == null || scope.isEmpty()) {
            return 0;
        }
        Decision_Maker_Rule__c rule = loadRule();
        Set<Id> ids = new Set<Id>();
        for (Opportunity o : scope) {
            ids.add(o.Id);
        }
        Map<Id, List<String>> names = dmContactNames(ids);

        List<Opportunity> dirty = new List<Opportunity>();
        for (Opportunity o : scope) {
            List<String> dmNames = names.get(o.Id);
            FlagResult f = computeFlags(o.IsClosed, o.Amount, dmNames, rule);
            if (o.Has_Decision_Maker__c != f.has
                    || o.Decision_Maker_Names__c != f.names
                    || o.Is_Decision_Maker_Missing__c != f.missing) {
                dirty.add(new Opportunity(
                    Id = o.Id,
                    Has_Decision_Maker__c = f.has,
                    Decision_Maker_Names__c = f.names,
                    Is_Decision_Maker_Missing__c = f.missing
                ));
            }
        }
        // House chunking (OpportunityStallService / AccountSatisfactionRebuilder):
        // List.subList is not Apex — buffer + flush at DML_CHUNK_SIZE.
        Integer saved = 0;
        List<Opportunity> buffer = new List<Opportunity>();
        for (Opportunity o : dirty) {
            buffer.add(o);
            if (buffer.size() >= DML_CHUNK_SIZE) {
                // Explicit system mode: from API 67.0 DML runs in USER context
                // by default; the queueable path must write the flags even when
                // the enqueueing rep is READ-only (PO CRUD spec, ADR-6 intent).
                Database.update(buffer, true, AccessLevel.SYSTEM_MODE);
                saved += buffer.size();
                buffer = new List<Opportunity>();
            }
        }
        if (!buffer.isEmpty()) {
            Database.update(buffer, true, AccessLevel.SYSTEM_MODE);
            saved += buffer.size();
        }
        return saved;
    }
}