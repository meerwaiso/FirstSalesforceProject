/**
 * [SCRUM-487] Constants and the per-transaction config cache for the automatic
 * Lead-owner distribution.
 *
 * WHY A CACHE: the trigger runs once per 200-record chunk of an import (AC3:
 * 2000 leads in one import). The roster, the region table, the absences, the
 * fallback person and the holiday list are read ONCE per transaction, never
 * per record (house SCRUM-424 "BusinessHours is looked up ONCE, not per
 * comment", SCRUM-449 "refreshForeignVisibility() once per transaction").
 *
 * WHY THE FAILURE IS VISIBLE (ADR-8): reading another user's config records
 * obeys record visibility and field FLS for the ACTING user. Measured as an
 * actual failure in SCRUM-449 ("Operation failed due to fields being
 * inaccessible on Sobject Opportunity"). So loadOnce() catches everything and
 * sets configLoadFailed; the handler then leaves Owner untouched and writes
 * Owner_Distribution__c = 'Config_Zugang', which the report counts — never a
 * silent green that behaves dead.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public without sharing class LeadOwnerDistributionConfig {

    // ---- the nine values of Lead.Owner_Distribution__c (§4.3) --------------
    public static final String REASON_REGION = 'Region';
    public static final String REASON_SKIPPED_ABSENT = 'Skipped_Absent';
    public static final String REASON_SKIPPED_VOLL = 'Skipped_Voll';
    public static final String REASON_OHNE_POSTALCODE = 'Ohne_Postalcode';
    public static final String REASON_REGION_OHNE_ELIGIBLE = 'Region_Ohne_Eligible';
    public static final String REASON_TWO_DAY_RULE = 'Two_Day_Rule';
    public static final String REASON_TAKEOVER_LIMIT = 'Takeover_Limit';
    public static final String REASON_HAND = 'Hand';
    public static final String REASON_CONFIG_ZUGANG = 'Config_Zugang';

    // The house definition of an OPEN lead (PO + Lead.Is_Due__c formula, M4).
    public static final List<String> OPEN_STATUSES =
        new List<String>{'Open - Not Contacted', 'Working - Contacted'};

    // Two working days (PO decision 5, counted from CreatedDate) and the
    // terminal state after two moves (AC12).
    public static final Integer TAKEOVER_WORKING_DAYS = 2;
    public static final Integer TAKEOVER_MAX_MOVES = 2;
    // A lead older than this cannot be a takeover candidate any more (bound
    // for the batch query, well above 30 working days).
    public static final Integer LOOKBACK_CALENDAR_DAYS = 60;
    public static final Integer DML_CHUNK_SIZE = 2000;
    public static final String CONFIG_READ_PS = 'SCRUM487_Config_Read';
    public static final String TRACE_READ_PS = 'SCRUM487_Lead_Trace_Read';
    public static final String TRACE_SYSTEM_PS = 'SCRUM487_Trace_System';
    public static final String CONFIG_SET_PS = 'SCRUM487_Config_Set';

    // Verified epoch anchor, a Thursday (house CaseReminderService, org-probed
    // 2026-10-02; Apex Date has no dayOfWeek()).
    private static final Date EPOCH_ANCHOR = Date.valueof('1970-01-01');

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

    // absences: user Id -> the Absence__c rows naming that user.
    public static Map<Id, List<Absence__c>> absencesByUser;
    // the ONE fallback person (SalesLeadFallback__c, singleton).
    public static Id fallbackUserId;
    // public holidays.
    public static List<SalesPublicHoliday__c> holidays;
    public static Map<Date, Boolean> isHolidayMemo;

    // open-lead counts of the roster, seeded once per transaction (ADR-4) and
    // tallied batch-internally so a chunk of 200 already balances.
    public static Map<Id, Integer> openCounts;

    // accessibility of the config fields for the ACTING user (ADR-8),
    // recomputed once per transaction, never cached across transactions.
    public static Map<String, Boolean> foreignVisible;

    private LeadOwnerDistributionConfig() {}

    // ---- working-day arithmetic (house CaseReminderService, M13) ----------
    // Mo-Fr via the epoch anchor; public holidays from SalesPublicHoliday__c
    // are removed on top (PO decision 2 — the house algorithm ignores them,
    // SCRUM-487 must not).
    public static Boolean isWorkingDay(Date d) {
        Long off = EPOCH_ANCHOR.daysBetween(d);
        Long w = Math.mod(off, 7L);       // 0=Do 1=Fr 2=Sa 3=So 4=Mo 5=Di 6=Mi
        return (w >= 4L) || (w <= 1L);
    }

    public static Boolean isHoliday(Date d) {
        if (isHolidayMemo == null) {
            isHolidayMemo = new Map<Date, Boolean>();
        }
        if (isHolidayMemo.containsKey(d)) {
            return isHolidayMemo.get(d);
        }
        Boolean hit = false;
        if (holidays != null) {
            for (SalesPublicHoliday__c h : holidays) {
                if (h.Holiday_Start__c != null && h.Holiday_End__c != null
                    && h.Holiday_Start__c <= d && h.Holiday_End__c >= d) {
                    hit = true;
                    break;
                }
            }
        }
        isHolidayMemo.put(d, hit);
        return hit;
    }

    // Werktage in the OPEN interval (from, to] — same convention as the house
    // CaseReminderService.workingDaysBetween, verified against 2026-01-05..12.
    public static Integer workingDaysBetween(Date from, Date to) {
        if (from == null || to == null || to <= from) {
            return 0;
        }
        Integer count = 0;
        Date d = from.addDays(1);
        while (d <= to) {
            if (isWorkingDay(d) && !isHoliday(d)) {
                count++;
            }
            d = d.addDays(1);
        }
        return count;
    }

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
        absencesByUser = new Map<Id, List<Absence__c>>();
        fallbackUserId = null;
        holidays = new List<SalesPublicHoliday__c>();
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
                    [SELECT Id, Rep__c, Region__c, Rotation_Seq__c,
                            Open_Lead_Limit__c
                     FROM DiscountApprovalManager__c]) {
                if (row.Rep__c == null || row.Rep__c.Id == null) {
                    continue;
                }
                Id userId = row.Rep__c.Id;
                rosterRowByUser.put(userId, row);
                if (row.Region__c != null && row.Region__c.Id != null) {
                    if (!memberRowsByRegionId.containsKey(row.Region__c.Id)) {
                        memberRowsByRegionId.put(row.Region__c.Id,
                            new List<DiscountApprovalManager__c>());
                    }
                    memberRowsByRegionId.get(row.Region__c.Id).add(row);
                }
            }
            for (Absence__c ab :
                    [SELECT Id, Absent_User__c, Start__c, End__c
                     FROM Absence__c]) {
                if (ab.Absent_User__c == null
                    || ab.Absent_User__c.Id == null) {
                    continue;
                }
                if (!absencesByUser.containsKey(ab.Absent_User__c.Id)) {
                    absencesByUser.put(ab.Absent_User__c.Id,
                        new List<Absence__c>());
                }
                absencesByUser.get(ab.Absent_User__c.Id).add(ab);
            }
            for (SalesLeadFallback__c fb :
                    [SELECT Id, Fallback_User__c FROM SalesLeadFallback__c]) {
                if (fb.Fallback_User__c != null
                    && fb.Fallback_User__c.Id != null) {
                    fallbackUserId = fb.Fallback_User__c.Id;
                    break;
                }
            }
            holidays = [SELECT Id, Holiday_Start__c, Holiday_End__c
                        FROM SalesPublicHoliday__c];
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
        foreignVisible.put('DiscountApprovalManager__c.Open_Lead_Limit__c',
            DiscountApprovalManager__c.Open_Lead_Limit__c.getDescribe().isAccessible());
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
