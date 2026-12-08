/**
 * [SCRUM-516] The ONE definition of the score (design: Score-Berechnung).
 *
 *   score(lead) = clamp(0, 100,
 *       sizePoints + industryPoints + sourcePoints + interestPoints)
 *
 * Bulkified by construction: the config is read once per transaction (cache),
 * the completed-task check is ONE aggregate query over the whole batch, the
 * write is ONE bulkified update. No SOQL and no DML per record.
 *
 * WRITE MECHANICS (ADR-3, measured):
 * - Apex DML bypasses FLS (SCRUM-436 probe, house CaseOpenCountRebuilder):
 *   Lead_Score__c stays edit=false for EVERY user (AC8) and the system can
 *   still write it. T2 re-probes this in Test-Org before handoff.
 * - Fresh sObjects carrying Id + the written fields only (house SCRUM-459):
 *   an update of a queried record writes every cached field, one of which may
 *   be unwritable for reasons unrelated to scoring.
 * - The update is Savepoint-wrapped (house SCRUM-476): an unrelated validation
 *   rule or lock must not kill the lead save — the score is simply not written
 *   and the Rebuild button repairs the state (design ADR-6).
 *
 * Open/closed semantics: a lead that is NOT open (converted or disqualified)
 * gets both fields set to null (AC4). The handler decides which leads reach
 * this method; the method itself never assumes.
 *
 * @author developer-agent
 * @date 2026-12-08
 */
public without sharing class LeadScoreService {

    public static final Integer MAX_SCORE = 100;
    public static final Integer MIN_SCORE = 0;

    /**
     * Compute score + reason for the given leads and write them.
     * Open leads get score/reason; non-open leads get both fields nulled (AC4).
     * On config load failure NOTHING is written (the lead save succeeds).
     */
    public static void computeForLeads(List<Lead> leads) {
        if (leads == null || leads.isEmpty()) {
            return;
        }
        LeadScoreConfig.loadOnce();
        if (LeadScoreConfig.loadFailed) {
            // ADR-6/ADR-8: visible state instead of a crash — no score is
            // written, the lead save survives, the Rebuilder repairs later.
            return;
        }

        // ONE task query for the whole batch (governor: no SOQL in a loop).
        Set<Id> leadIds = new Set<Id>();
        for (Lead l : leads) {
            leadIds.add(l.Id);
        }
        Set<Id> withCompletedTask = new Set<Id>();
        for (AggregateResult ar : [
                SELECT WhoId FROM Task
                WHERE WhoId IN :leadIds AND Status = 'Completed'
                GROUP BY WhoId]) {
            withCompletedTask.add((Id) ar.get('WhoId'));
        }

        List<Lead> write = new List<Lead>();
        for (Lead l : leads) {
            if (!isOpen(l)) {
                // AC4: converted / disqualified leads carry no score.
                write.add(new Lead(
                    Id = l.Id,
                    Lead_Score__c = null,
                    Lead_Score_Reason__c = null));
                continue;
            }
            Integer sizePts = sizePoints(l);
            Integer indPts = industryPoints(l);
            Integer srcPts = sourcePoints(l);
            Integer intPts = withCompletedTask.contains(l.Id)
                ? (LeadScoreConfig.interestPoints == null
                    ? 0 : LeadScoreConfig.interestPoints)
                : 0;
            Integer raw = sizePts + indPts + srcPts + intPts;
            Integer score = clamp(raw);
            write.add(new Lead(
                Id = l.Id,
                Lead_Score__c = score,
                Lead_Score_Reason__c =
                    reason(sizePts, indPts, srcPts, intPts, score)));
        }

        if (write.isEmpty()) {
            return;
        }
        Savepoint scored = Database.setSavepoint();
        try {
            update write; // ONE bulkified statement
        } catch (Exception e) {
            // An unrelated rule/lock refused the write: roll the statement
            // back so no lead ends up half-written and the lead save — the
            // conversion or the edit itself — continues (design ADR-6).
            Database.Rollback(scored);
        }
    }

    /**
     * Backfill / full recompute entry point for Anonymous Apex and the
     * Rebuild button. Walks the WHOLE open-lead stock (no LastModified
     * filter — house Rebuilder pattern) in batches of 200 and calls the same
     * bulkified service. Idempotent, repeatable.
     *
     * @return number of leads processed
     */
    public static Integer recomputeAll() {
        Integer processed = 0;
        Id lastId = null;
        while (true) {
            // Only the OPEN stock: closed leads already carry null (AC4) and
            // rescanning them would be DML on records that need nothing.
            List<Lead> batch = [
                SELECT Id, IsConverted, Status, Industry, LeadSource,
                       NumberOfEmployees
                FROM Lead
                WHERE Id > :lastId
                  AND IsConverted = false
                  AND Status != 'Closed - Converted'
                  AND Status != 'Closed - Not Converted'
                ORDER BY Id
                LIMIT 200
            ];
            if (batch.isEmpty()) {
                break;
            }
            lastId = batch[batch.size() - 1].Id;
            computeForLeads(batch);
            processed += batch.size();
            if (Limits.getLimitQueryRows() - Limits.getQueryRows() < 200) {
                // Governor guard: never spin into the SOQL row limit.
                break;
            }
        }
        return processed;
    }

    // ---- the four signals (each 0 when the value is missing — PO assumption) --

    /** Size: NumberOfEmployees inside an inclusive band; overlapping bands ->
     *  the highest points win (ADR-4); missing value -> 0. */
    public static Integer sizePoints(Lead l) {
        if (l.NumberOfEmployees == null) {
            return 0;
        }
        Decimal n = l.NumberOfEmployees;
        Integer best = 0;
        for (LeadScoreConfig.SizeBand b : LeadScoreConfig.sizeBands) {
            boolean vonOk = b.von == null || n >= b.von;
            boolean bisOk = b.bis == null || n <= b.bis;
            if (vonOk && bisOk && b.points > best) {
                best = b.points;
            }
        }
        return best;
    }

    /** Industry: exact API value match; blank lead value -> 0. */
    public static Integer industryPoints(Lead l) {
        if (String.isBlank(l.Industry)) {
            return 0;
        }
        Integer pts = LeadScoreConfig.industryPoints.get(l.Industry);
        return pts == null ? 0 : pts;
    }

    /** Source: exact API value match; blank lead value -> 0. */
    public static Integer sourcePoints(Lead l) {
        if (String.isBlank(l.LeadSource)) {
            return 0;
        }
        Integer pts = LeadScoreConfig.sourcePoints.get(l.LeadSource);
        return pts == null ? 0 : pts;
    }

    /** Clamp to [0,100] — AC1 guaranteed even when Pflege sums above 100. */
    public static Integer clamp(Integer raw) {
        if (raw == null) {
            return MIN_SCORE;
        }
        if (raw < MIN_SCORE) {
            return MIN_SCORE;
        }
        if (raw > MAX_SCORE) {
            return MAX_SCORE;
        }
        return raw;
    }

    /** A lead is open when it is not converted and its status is not closed. */
    public static Boolean isOpen(Lead l) {
        return !l.IsConverted
            && l.Status != null
            && !LeadScoreConfig.CLOSED_STATUSES.contains(l.Status);
    }

    /**
     * Reason text (design): all four signals listed, also the 0-point ones —
     * explains high AND low scores. Summe = the stored (clamped) score, so the
     * text always explains the number the user sees. <= 255 chars by
     * construction (four short segments + the clamped score).
     */
    public static String reason(Integer sizePts, Integer indPts,
                                Integer srcPts, Integer intPts, Integer score) {
        return 'Größe: ' + sizePts + ' P | Branche: ' + indPts
            + ' P | Quelle: ' + srcPts + ' P | Aktivität: ' + intPts
            + ' P | Summe: ' + score;
    }
}