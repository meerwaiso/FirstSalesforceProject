/**
 * [SCRUM-487] Constants and the per-transaction config cache for the automatic
 * Lead-owner distribution - REGION DISTRIBUTION ONLY.
 *
 * CUT 2026-11-29: the capacity limit and the two-working-day takeover rule
 * (AC9, AC11/AC12) are not in this cut. Their config objects
 * (SalesPublicHoliday__c, Open_Lead_Limit__c, Takeover_Count__c) and their
 * working-day arithmetic live with a later story.
 *
 * SCRUM-536 EXTENDS THIS CLASS (2026-12-16): country -> region mapping
 * (SalesRegionAssignment__c.Countries__c, country-first with the postal code
 * staying as fallback, ADR-2), the absence skip reading Absence__c once per
 * transaction (AC3, ADR-5), and the fallback QUEUE (Group 'SalesOps_Fallback')
 * replacing the fallback PERSON - which is no longer read, its field stays
 * untouched (ADR-3, drift gate). Redistribution transactions are marked with
 * redistributionRun so markHandMove does not stamp a batch write as a hand
 * move (ADR-4, finding B4).
 *
 * WHY A CACHE: the trigger runs once per 200-record chunk of an import (AC3:
 * 2000 leads in one import). The roster, the region table, the absence
 * windows and the fallback queue are read ONCE per transaction, never per
 * record (house SCRUM-424 "BusinessHours is looked up ONCE, not per comment",
 * SCRUM-449 "refreshForeignVisibility() once per transaction").
 *
 * WHY THE FAILURE IS VISIBLE (ADR-8): reading another user's config records
 * obeys record visibility and field FLS for the ACTING user. Measured as an
 * actual failure in SCRUM-449 ("Operation failed due to fields being
 * inaccessible on Sobject Opportunity"). So loadOnce() catches everything and
 * sets loadFailed; the handler then leaves Owner untouched and writes
 * Owner_Distribution__c = 'Config_Zugang', which the report counts - never a
 * silent green that behaves dead.
 *
 * @author developer-agent
 * @date 2026-11-29 (SCRUM-536 extension 2026-12-16)
 */
public without sharing class LeadOwnerDistributionConfig {

    // ---- the reasons of Lead.Owner_Distribution__c -------------------------
    // 'Skipped_Voll', 'Two_Day_Rule' and 'Takeover_Limit' stay reserved for a
    // later story. 'Skipped_Absent' stays reserved too: SCRUM-536 skips an
    // absent rep WITHOUT writing that value - the lead simply goes to the
    // next colleague (ADR-5).
    public static final String REASON_REGION = 'Region';
    public static final String REASON_COUNTRY = 'Country';
    public static final String REASON_OHNE_POSTALCODE = 'Ohne_Postalcode';
    public static final String REASON_REGION_OHNE_ELIGIBLE = 'Region_Ohne_Eligible';
    public static final String REASON_REASSIGNED = 'Reassigned_Deactivation';
    public static final String REASON_HAND = 'Hand';
    public static final String REASON_CONFIG_ZUGANG = 'Config_Zugang';

    // SCRUM-536 ADR-3: the fallback is the sales-ops QUEUE, resolved by
    // DeveloperName (Ids differ per org, so no Id lives in source).
    public static final String QUEUE_DEVELOPER_NAME = 'SalesOps_Fallback';

    // The house definition of an OPEN lead (PO + Lead.Is_Due__c formula, M4).
    public static final List<String> OPEN_STATUSES =
        new List<String>{'Open - Not Contacted', 'Working - Contacted'};

    public static final String CONFIG_READ_PS = 'SCRUM487_Config_Read';
    public static final String TRACE_READ_PS = 'SCRUM487_Lead_Trace_Read';
    public static final String TRACE_SYSTEM_PS = 'SCRUM487_Trace_System';
    public static final String CONFIG_SET_PS = 'SCRUM487_Config_Set';

    // ---- per-transaction cache --------------------------------------------
    public static Boolean loaded = false;
    public static Boolean loadFailed = false;

    // region record -> its Region_Name__c; and postal prefix -> the region names
    // claiming it (a List, so a collision is countable, §2.4a).
    public static Map<Id, String> regionNameById;
    public static Map<String, String> regionByIdByName;
    public static Map<String, List<String>> namesByPrefix;
    public static List<String> allPrefixes;

    // SCRUM-536: country name (the shape Lead.Country actually holds - R-1:
    // measured names, not ISO-2) -> the region names claiming it (a List,
    // so a country claimed by two regions is countable via the '?!' marker,
    // ADR-2 - same collision shape as the postal prefixes).
    public static Map<String, List<String>> namesByCountry;

    // roster: user Id -> its roster row; region record Id -> its member rows.
    public static Map<Id, DiscountApprovalManager__c> rosterRowByUser;
    public static Map<Id, List<DiscountApprovalManager__c>> memberRowsByRegionId;

    // SCRUM-536 ADR-3: the fallback QUEUE (Group 'SalesOps_Fallback'). Null
    // when the queue is missing or unreadable -> the Config_Zugang tier for
    // the leads that need the fallback. The 487 fallback PERSON
    // (SalesLeadFallback__c) is no longer read; its field stays untouched
    // (drift gate).
    public static Id fallbackQueueId;

    // SCRUM-536 AC3: users with an ACTIVE absence window as of today. An open
    // window (End__c null) counts as absent until edited (O-5, PO-confirmed).
    public static Set<Id> absentUserIds;

    // SCRUM-536 ADR-4 / finding B4: true while LeadRedistributionBatch owns
    // the transaction's DML, so markHandMove does not stamp a redistribution
    // as a hand move. The batch sets and resets it around its own update.
    public static Boolean redistributionRun = false;

    // open-lead counts of the roster, seeded once per transaction (ADR-4) and
    // tallied batch-internally so a chunk of 200 already balances (AC6).
    public static Map<Id, Integer> openCounts;

    // accessibility of the config fields for the ACTING user (ADR-8),
    // recomputed once per transaction, never cached across transactions.
    public static Map<String, Boolean> foreignVisible;

    private LeadOwnerDistributionConfig() {}

    // ---- config load (once per transaction) -------------------------------
    public static void loadOnce() {
        if (loaded) {
            return;
        }
        loaded = true;
        regionNameById = new Map<Id, String>();
        regionByIdByName = new Map<String, String>();
        namesByPrefix = new Map<String, List<String>>();
        namesByCountry = new Map<String, List<String>>();
        allPrefixes = new List<String>();
        rosterRowByUser = new Map<Id, DiscountApprovalManager__c>();
        memberRowsByRegionId = new Map<Id, List<DiscountApprovalManager__c>>();
        absentUserIds = new Set<Id>();
        fallbackQueueId = null;
        try {
            refreshForeignVisibility();
            if (configFieldsInvisible()) {
                loadFailed = true;
                return;
            }
            for (SalesRegionAssignment__c r :
                    [SELECT Id, Region_Name__c, Postal_Areas__c, Countries__c
                     FROM SalesRegionAssignment__c]) {
                if (r.Region_Name__c == null) {
                    continue;
                }
                regionNameById.put(r.Id, r.Region_Name__c);
                regionByIdByName.put(r.Region_Name__c, r.Id);
                // SCRUM-536: country codes, same collision-tolerant shape as
                // the postal prefixes - a List per code, '?!' on a clash.
                if (r.Countries__c != null) {
                    for (String raw : r.Countries__c.split(',')) {
                        String c = raw == null ? '' : raw.trim().toUpperCase();
                        if (c == '') {
                            continue;
                        }
                        if (!namesByCountry.containsKey(c)) {
                            namesByCountry.put(c, new List<String>());
                        }
                        namesByCountry.get(c).add(r.Region_Name__c);
                    }
                }
                if (r.Postal_Areas__c == null) {
                    continue;
                }
                for (String raw : r.Postal_Areas__c.split(',')) {
                    String p = raw == null ? '' : raw.trim();
                    if (p == '') {
                        continue;
                    }
                    if (!namesByPrefix.containsKey(p)) {
                        namesByPrefix.put(p, new List<String>());
                        allPrefixes.add(p);
                    }
                    namesByPrefix.get(p).add(r.Region_Name__c);
                }
            }
            for (DiscountApprovalManager__c row :
                    [SELECT Id, Rep__c, Region__c, Rotation_Seq__c
                     FROM DiscountApprovalManager__c]) {
                if (row.Rep__c == null) {
                    continue;
                }
                Id userId = row.Rep__c;
                rosterRowByUser.put(userId, row);
                if (row.Region__c != null) {
                    if (!memberRowsByRegionId.containsKey(row.Region__c)) {
                        memberRowsByRegionId.put(row.Region__c,
                            new List<DiscountApprovalManager__c>());
                    }
                    memberRowsByRegionId.get(row.Region__c).add(row);
                }
            }
            // SCRUM-536 AC3: the absence windows, ONE read per transaction.
            // A window is active when it has started (Start__c <= today, or
            // unset) and has not ended (End__c >= today, or unset = absent
            // until edited, O-5 PO-confirmed - a deliberate deviation from the
            // 457 "blank End__c = incomplete" reading, see ADR-5). In the MAIN
            // try on purpose: an unreadable absence table must not decide
            // nothing silently (the 449 trap) - it fails into Config_Zugang.
            Date today = Date.today();
            for (Absence__c a :
                    [SELECT Absent_User__c, Start__c, End__c FROM Absence__c]) {
                if (a.Absent_User__c == null) {
                    continue;
                }
                Boolean started = (a.Start__c == null || a.Start__c <= today);
                Boolean notEnded = (a.End__c == null || a.End__c >= today);
                if (started && notEnded) {
                    absentUserIds.add(a.Absent_User__c);
                }
            }
            // SCRUM-536 ADR-3: the fallback queue. Its OWN try/catch (dev
            // decision D2): an unreadable Group must not take the whole region
            // distribution down - the leads that need the fallback then hit
            // the Config_Zugang tier, region leads keep distributing.
            try {
                for (Group g : [SELECT Id FROM Group
                                WHERE DeveloperName = :QUEUE_DEVELOPER_NAME
                                  AND Type = 'Queue' LIMIT 1]) {
                    fallbackQueueId = g.Id;
                }
            } catch (Exception queueErr) {
                fallbackQueueId = null;
            }
        } catch (Exception e) {
            // A-8: an unreadable config is a countable state, not a crash.
            loadFailed = true;
        }
    }

    public static void refreshForeignVisibility() {
        foreignVisible = new Map<String, Boolean>();
        foreignVisible.put('DiscountApprovalManager__c.Region__c',
            DiscountApprovalManager__c.Region__c.getDescribe().isAccessible());
        foreignVisible.put('DiscountApprovalManager__c.Rotation_Seq__c',
            DiscountApprovalManager__c.Rotation_Seq__c.getDescribe().isAccessible());
    }

    // A roster whose region role cannot be read decides nothing: without
    // Region__c every region would silently have no member, which looks alive
    // and behaves dead (the SCRUM-449 trap).
    // Any missing grant means the region role cannot be read at all: the roster
    // would silently decide nothing (ADR-8).
    private static Boolean configFieldsInvisible() {
        return foreignVisible == null
            || foreignVisible.values().contains(false);
    }

    public static void seedCounts() {
        if (openCounts != null) {
            return;
        }
        openCounts = new Map<Id, Integer>();
        if (rosterRowByUser.isEmpty()) {
            return;
        }
        Set<Id> rosterIds = new Set<Id>();
        for (Id uid : rosterRowByUser.keySet()) {
            rosterIds.add(uid);
        }
        // SCRUM-488 house pattern: a bound Set is rewritten by the compiler to
        // a tmpVarN bind slot that a test-context transaction never emits -
        // measured as "System.QueryException: Variable does not exist:
        // tmpVar1" (docs/SCRUM-487-notizen.md, gate 8). Bind List copies.
        List<Id> rosterList = new List<Id>(rosterIds);
        List<String> statusList = new List<String>(OPEN_STATUSES);
        for (Lead row : [SELECT Id, OwnerId FROM Lead
                         WHERE Status IN :statusList
                           AND OwnerId IN :rosterList]) {
            if (row.OwnerId != null) {
                if (!openCounts.containsKey(row.OwnerId)) {
                    openCounts.put(row.OwnerId, 0);
                }
                openCounts.put(row.OwnerId,
                    openCounts.get(row.OwnerId) + 1);
            }
        }
    }
}