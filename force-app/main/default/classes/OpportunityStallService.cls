/**
 * [SCRUM-505] OpportunityStallService — the ONLY place the stall rules live.
 *
 * Rule contract (docs/SCRUM-505-design.md §3):
 *   open    = IsClosed = false — house Single Source of Truth (SCRUM-416 ADR-3 /
 *             SCRUM-449): there is NO Status field on Opportunity.
 *   anchor  = ISBLANK(LastStageChangeDate) ? CreatedDate : LastStageChangeDate —
 *             identical to the released SCRUM-477 day counter, so the stored
 *             flags and the visible number can never disagree.
 *   days    = anchor.date().daysBetween(Date.today()) — the same expression the
 *             SCRUM-477 test verified against Stage_Days_In_Current_Stage__c
 *             (SCRUM477StageDaysReadTest T2: 40-day fixture, house note 493:
 *             expectation derived from the record, never from Datetime.now()).
 *   limit   = Limit_Days__c of the Stage_Stall_Limit__c record whose
 *             StageName__c equals the current StageName. NO record -> both
 *             flags false (PO decision: a stage without a limit is not
 *             evaluated, no implicit default).
 *   stalled = days > limit (strictly over — a deal AT the limit is warning).
 *   warning = !stalled && days * 5 >= limit * 4 (integer form of days >= 0.8*limit,
 *             no float rounding questions). Boundary: days == limit -> warning.
 *   closed  -> both flags false, always (AC3).
 *
 * Bulkification: applyRules() is pure Apex over records already in hand (0 SOQL);
 * recomputeAll() = 2 SOQL (open Opportunities + all limit records, <= 10 rows)
 * + chunked DML (house DML_CHUNK_SIZE = 2000). No SOQL in any record loop.
 * Every DML writes FRESH sObjects carrying Id + the two flags only (house
 * SCRUM-459: `update` rewrites every cached field, one may be unwritable).
 *
 * without sharing: the scheduler and limit-trigger paths must see every record
 * organisation-wide, independent of the running user's sharing (house
 * rationale SCRUM-449). Apex writes bypass FLS by default — house-proven
 * (SCRUM-436 probe 707WU00001LcArj: trigger wrote a read-only field under a
 * read-only user, no exception), so the Read-PS may stay editable=false.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class OpportunityStallService {

    @TestVisible private static final Integer DML_CHUNK_SIZE = 2000;

    // ---- Pure rule evaluation over records already in hand ------------------
    /**
     * Applies the rule contract to one record and sets the two flags on it.
     * @return true when at least one flag changed (record must be saved)
     */
    public static Boolean applyRules(Opportunity o, Map<String, Integer> limits) {
        Boolean stalled = false;
        Boolean warning = false;

        if (!o.IsClosed) {
            // 'limit' ist ein reserviertes Apex-Identifikator (SOQL-LIMIT) —
            // Haus-Notiz: reservierte Wörter nie als Variablennamen.
            Integer stageLimit = limits.get(o.StageName);
            if (stageLimit != null) {
                Integer days = daysInStage(o);
                stalled = days > stageLimit;
                warning = !stalled && (days * 5 >= stageLimit * 4);
            }
            // limit == null -> both stay false (PO: no implicit default)
        }
        // closed -> both stay false (AC3), regardless of any limit

        Boolean changed = false;
        if (o.Is_Stalled__c != stalled) {
            o.Is_Stalled__c = stalled;
            changed = true;
        }
        if (o.Is_Early_Warning__c != warning) {
            o.Is_Early_Warning__c = warning;
            changed = true;
        }
        return changed;
    }

    /**
     * Whole days the record has sat in its current stage — the same anchor and
     * the same expression as the released SCRUM-477 day counter.
     */
    @TestVisible public static Integer daysInStage(Opportunity o) {
        if (o.IsClosed) {
            return 0;
        }
        Datetime anchor = (o.LastStageChangeDate != null) ? o.LastStageChangeDate : o.CreatedDate;
        if (anchor == null) {
            return 0;
        }
        return anchor.date().daysBetween(Date.today());
    }

    // ---- Limit records: one SOQL, never in a loop ----------------------------
    public static Map<String, Integer> loadLimits() {
        Map<String, Integer> limits = new Map<String, Integer>();
        for (Stage_Stall_Limit__c l : [SELECT StageName__c, Limit_Days__c FROM Stage_Stall_Limit__c]) {
            limits.put(l.StageName__c, Integer.valueOf(l.Limit_Days__c));
        }
        return limits;
    }

    // ---- Chunked DML over evaluated records ----------------------------------
    /**
     * Evaluates the scope and saves only the records whose flags changed, as
     * fresh sObjects carrying Id + the two flags (house SCRUM-459).
     * @return number of records saved
     */
    public static Integer recomputeScope(List<Opportunity> scope) {
        Map<String, Integer> limits = loadLimits();
        List<Opportunity> dirty = new List<Opportunity>();
        for (Opportunity o : scope) {
            if (applyRules(o, limits)) {
                dirty.add(new Opportunity(
                    Id = o.Id,
                    Is_Stalled__c = o.Is_Stalled__c,
                    Is_Early_Warning__c = o.Is_Early_Warning__c
                ));
            }
        }
        // House chunking (OpportunityRiskService / AccountSatisfactionRebuilder):
        // List.subList is not Apex — buffer + flush at DML_CHUNK_SIZE.
        Integer saved = 0;
        List<Opportunity> buffer = new List<Opportunity>();
        for (Opportunity o : dirty) {
            buffer.add(o);
            if (buffer.size() >= DML_CHUNK_SIZE) {
                update buffer;
                saved += buffer.size();
                buffer = new List<Opportunity>();
            }
        }
        if (!buffer.isEmpty()) {
            update buffer;
            saved += buffer.size();
        }
        return saved;
    }

    // ---- Nightly / backfill path ---------------------------------------------
    /**
     * Recomputes every open Opportunity (AC8 backfill + nightly job).
     * @return number of records saved
     */
    public static Integer recomputeAll() {
        List<Opportunity> open = [
            SELECT Id, StageName, IsClosed, LastStageChangeDate, CreatedDate,
                   Is_Stalled__c, Is_Early_Warning__c
            FROM Opportunity
            WHERE IsClosed = false
        ];
        return recomputeScope(open);
    }

    /**
     * Recomputes the open Opportunities of ONE stage — called by
     * StageStallLimitTrigger so a limit create/edit/delete applies immediately
     * to all open deals of that stage (AC4).
     * @return number of records saved
     */
    public static Integer recomputeForStage(String stageName) {
        List<Opportunity> open = [
            SELECT Id, StageName, IsClosed, LastStageChangeDate, CreatedDate,
                   Is_Stalled__c, Is_Early_Warning__c
            FROM Opportunity
            WHERE IsClosed = false AND StageName = :stageName
        ];
        return recomputeScope(open);
    }
}
