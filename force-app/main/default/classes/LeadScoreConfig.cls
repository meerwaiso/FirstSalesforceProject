/**
 * [SCRUM-516] Per-transaction cache of the point values (ADR-3, house SCRUM-487
 * loadOnce() form).
 *
 * WHY A CACHE: the score trigger runs once per 200-record chunk of an import and
 * the Rebuilder runs over the whole open-lead stock. The point values are read
 * ONCE per transaction, never per record (house SCRUM-487/424/449).
 *
 * WHY THE FAILURE IS VISIBLE (house ADR-8): reading the config obeys the FLS of
 * the ACTING user (measured 449/487/505 in this project). The trigger runs in
 * the context of whoever saves the lead, so a missing read grant must not crash
 * the save: loadOnce() catches everything and sets loadFailed; the handler then
 * writes NO score and the lead save succeeds — the state is repairable via the
 * Rebuild button (design ADR-6). Under OP-1/R1 (Config READ for every user with
 * lead access, via SCRUM516_LeadScore_Read) this path must not trigger for
 * sales users — the Developer probes it anyway (T2/T4).
 *
 * Sharing: Lead_Score_Config__c is ReadWrite (house 487 config objects), so
 * record visibility is not the issue; field FLS is (see above).
 *
 * @author developer-agent
 * @date 2026-12-08
 */
public without sharing class LeadScoreConfig {

    // ---- signal API values (picklist Signal__c) ----------------------------
    public static final String SIGNAL_SIZE = 'Size';
    public static final String SIGNAL_INDUSTRY = 'Industry';
    public static final String SIGNAL_SOURCE = 'Source';
    public static final String SIGNAL_INTEREST = 'Interest';

    /** Fixed match value of an Interest row (design data model). */
    public static final String INTEREST_MATCH_VALUE = 'Completed_Activity';

    /** The house definition of an OPEN lead (LeadOwnerDistributionConfig, M4). */
    public static final List<String> OPEN_STATUSES =
        new List<String>{'Open - Not Contacted', 'Working - Contacted'};

    /** The two closed statuses (AC4: no score after conversion/disqualification). */
    public static final List<String> CLOSED_STATUSES =
        new List<String>{'Closed - Converted', 'Closed - Not Converted'};

    // ---- per-transaction cache ----------------------------------------------
    public static Boolean loaded = false;
    public static Boolean loadFailed = false;

    /** Size bands (inclusive von/bis; bis == null = unlimited). */
    public static List<SizeBand> sizeBands;
    /** Industry: exact API value -> points. */
    public static Map<String, Integer> industryPoints;
    /** Source: exact API value -> points. */
    public static Map<String, Integer> sourcePoints;
    /** Interest: points of the Interest row (null = no row configured). */
    public static Integer interestPoints;

    /** One Size band: [von, bis] inclusive; bis == null means unlimited. */
    public class SizeBand {
        public Decimal von;
        public Decimal bis;
        public Integer points;
    }

    private LeadScoreConfig() {}

    /** Load the point values once per transaction; never per record. */
    public static void loadOnce() {
        if (loaded) {
            return;
        }
        loaded = true;
        sizeBands = new List<SizeBand>();
        industryPoints = new Map<String, Integer>();
        sourcePoints = new Map<String, Integer>();
        interestPoints = null;
        try {
            if (configFieldsInvisible()) {
                // ADR-8: an unreadable config is a visible state, not a crash.
                loadFailed = true;
                return;
            }
            for (Lead_Score_Config__c row :
                    [SELECT Signal__c, Match_Value__c, Band_von__c, Band_bis__c, Points__c
                     FROM Lead_Score_Config__c]) {
                route(row);
            }
        } catch (Exception e) {
            loadFailed = true;
        }
    }

    /**
     * Drop the per-transaction cache so the next loadOnce() re-reads. Called by
     * LeadScoreConfigTrigger on every insert/update: a changed point value makes
     * the cache stale, and AC2 requires the rebuild to see the NEW values.
     *
     * In production each rebuild batch chunk is its own transaction, so statics
     * reset between chunks and this is belt-and-braces. It is load-bearing in
     * the AC2/rebuilder tests, where the lead is saved and the config seeded in
     * ONE transaction: without it the batch reuses the empty cache from the
     * first (pre-config) loadOnce and scores 0 — measured red 2026-12-08.
     */
    public static void invalidate() {
        loaded = false;
        loadFailed = false;
    }

    /** True when the acting user cannot read the config at all (ADR-8). */
    private static Boolean configFieldsInvisible() {
        return !Lead_Score_Config__c.Signal__c.getDescribe().isAccessible()
            || !Lead_Score_Config__c.Points__c.getDescribe().isAccessible();
    }

    private static void route(Lead_Score_Config__c row) {
        Integer pts = row.Points__c == null ? 0 : row.Points__c.intValue();
        String signal = row.Signal__c;
        if (signal == SIGNAL_SIZE) {
            SizeBand b = new SizeBand();
            b.von = row.Band_von__c;
            b.bis = row.Band_bis__c; // null = unlimited
            b.points = pts;
            sizeBands.add(b);
        } else if (signal == SIGNAL_INDUSTRY) {
            if (String.isNotBlank(row.Match_Value__c)) {
                industryPoints.put(row.Match_Value__c.trim(), pts);
            }
        } else if (signal == SIGNAL_SOURCE) {
            if (String.isNotBlank(row.Match_Value__c)) {
                sourcePoints.put(row.Match_Value__c.trim(), pts);
            }
        } else if (signal == SIGNAL_INTEREST) {
            // Design: the Interest row carries the fixed match value
            // Completed_Activity. Several Interest rows would be a Pflege error;
            // the highest points win, same deterministic rule as overlapping
            // Size bands (ADR-4).
            if (interestPoints == null || pts > interestPoints) {
                interestPoints = pts;
            }
        }
    }
}