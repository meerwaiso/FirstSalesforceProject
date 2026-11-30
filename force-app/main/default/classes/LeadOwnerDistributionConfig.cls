/**
 * [SCRUM-487] Constants and the per-transaction config cache for the automatic
 * Lead-owner distribution - REGION DISTRIBUTION ONLY.
 *
 * CUT 2026-11-29: the absence skip, the capacity limit and the two-working-day
 * takeover rule (AC7-AC9, AC11/AC12) are not in this PR any more. Their config
 * objects (Absence__c rows, SalesPublicHoliday__c, Open_Lead_Limit__c,
 * Takeover_Count__c) and their working-day arithmetic live with the follow-up
 * story. What ships here is: postal code -> region, the roster with its
 * rotation order, the fallback person, and the fairness tally.
 *
 * WHY A CACHE: the trigger runs once per 200-record chunk of an import (AC3:
 * 2000 leads in one import). The roster, the region table and the fallback
 * person are read ONCE per transaction, never per record (house SCRUM-424
 * "BusinessHours is looked up ONCE, not per comment", SCRUM-449
 * "refreshForeignVisibility() once per transaction").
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
 * @date 2026-11-29
 */
public without sharing class LeadOwnerDistributionConfig {

    // ---- the reasons of Lead.Owner_Distribution__c (this cut) -------------
    // 'Skipped_Absent', 'Skipped_Voll', 'Two_Day_Rule' and 'Takeover_Limit'
    // belong to the follow-up story and are NOT a value set here.
    public static final String REASON_REGION = 'Region';
    public static final String REASON_OHNE_POSTALCODE = 'Ohne_Postalcode';
    public static final String REASON_REGION_OHNE_ELIGIBLE = 'Region_Ohne_Eligible';
    public static final String REASON_HAND = 'Hand';
    public static final String REASON_CONFIG_ZUGANG = 'Config_Zugang';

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

    // roster: user Id -> its roster row; region record Id -> its member rows.
    public static Map<Id, DiscountApprovalManager__c> rosterRowByUser;
    public static Map<Id, List<DiscountApprovalManager__c>> memberRowsByRegionId;

    // the ONE fallback person (SalesLeadFallback__c, singleton).
    public static Id fallbackUserId;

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
        allPrefixes = new List<String>();
        rosterRowByUser = new Map<Id, DiscountApprovalManager__c>();
        memberRowsByRegionId = new Map<Id, List<DiscountApprovalManager__c>>();
        fallbackUserId = null;
        try {
            refreshForeignVisibility();
            if (configFieldsInvisible()) {
                loadFailed = true;
                return;
            }
            for (SalesRegionAssignment__c r :
                    [SELECT Id, Region_Name__c, Postal_Areas__c
                     FROM SalesRegionAssignment__c]) {
                if (r.Region_Name__c == null) {
                    continue;
                }
                regionNameById.put(r.Id, r.Region_Name__c);
                regionByIdByName.put(r.Region_Name__c, r.Id);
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
            for (SalesLeadFallback__c fb :
                    [SELECT Id, Fallback_User__c FROM SalesLeadFallback__c]) {
                if (fb.Fallback_User__c != null) {
                    fallbackUserId = fb.Fallback_User__c;
                    break;
                }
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
        // SOQL binds a Set<Id> directly (no List conversion needed).
        for (Lead row : [SELECT Id, OwnerId FROM Lead
                         WHERE Status IN :OPEN_STATUSES
                           AND OwnerId IN :rosterIds]) {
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
