/**
 * [SCRUM-487] The distribution rule as pure functions (§4.2, ADR-2/4/8).
 *
 * No DML and no side effect here — the Handler (trigger side) and the
 * TakeoverBatch (scheduler side) decide what to write, this class only answers
 * "who takes this lead, and why". Every config value comes from the
 * per-transaction cache in LeadOwnerDistributionConfig, so a 2000-record
 * import costs the config reads ONCE, not once per record (ADR-4, house
 * SCRUM-424/449).
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public without sharing class LeadOwnerDistributionService {

    /**
     * A-3 · transaction flag. The two-day batch performs an explicit `update`,
     * and to the beforeUpdate half of the trigger that update looks exactly
     * like a hand move. Without this flag AC11 (the batch moves the lead) and
     * AC13 (a hand move is never undone) contradict each other. House shape:
     * CaseCommentFirstResponse.isReceiving / CaseReminderService.isReceiving.
     */
    public static Boolean automaticMoveInProgress = false;

    /**
     * §4.2 · the region a postal code belongs to: the LONGEST matching prefix
     * wins, so '2' and '21' can coexist (§2.4a). Blank / unknown -> null.
     * Two regions claiming the same prefix is a config error: the name comes
     * back with a '?!' suffix, which the Tester counts in the report — a
     * silently wrong region would be invisible.
     *
     * @param postalCode Lead.PostalCode, read only — never written back
     * @return region name (with '?!' on a collision) or null
     */
    public static String resolveRegion(String postalCode) {
        String pc = (postalCode == null) ? null : postalCode.trim();
        if (pc == null || pc == '') {
            return null;
        }
        Integer bestLen = -1;
        List<String> bestNames = null;
        for (String prefix : LeadOwnerDistributionConfig.allPrefixes) {
            if (prefix != null && pc.startsWithIgnoreCase(prefix)) {
                if (prefix.length() > bestLen) {
                    bestLen = prefix.length();
                    bestNames = LeadOwnerDistributionConfig.namesByPrefix.get(prefix);
                }
            }
        }
        if (bestNames == null || bestNames.isEmpty()) {
            return null;
        }
        if (bestNames.size() > 1) {
            return bestNames[0] + '?!';
        }
        return bestNames[0];
    }

    /** The roster rows that serve a region (empty list, never null). */
    public static List<DiscountApprovalManager__c> membersOfRegion(String regionName) {
        List<DiscountApprovalManager__c> empty =
            new List<DiscountApprovalManager__c>();
        if (regionName == null) {
            return empty;
        }
        Id regionId = LeadOwnerDistributionConfig.regionByIdByName.get(regionName);
        if (regionId == null) {
            return empty;
        }
        List<DiscountApprovalManager__c> rows =
            LeadOwnerDistributionConfig.memberRowsByRegionId.get(regionId);
        return (rows == null) ? empty : rows;
    }

    /**
     * AC7 · absent today? Absence__c.Start__c <= today <= Absence__c.End__c,
     * both dates inclusive (same rule as SCRUM-457). An inverted range
     * (Start > End) is never absent — the safety net for the case the
     * Absence_Dates_Ordered validation rule cannot be shipped.
     */
    public static Boolean absentOn(Id userId, Date today) {
        if (userId == null) {
            return false;
        }
        List<Absence__c> rows = LeadOwnerDistributionConfig.absencesByUser.get(userId);
        if (rows == null) {
            return false;
        }
        for (Absence__c ab : rows) {
            if (ab.Start__c != null && ab.End__c != null
                && ab.Start__c <= today && ab.End__c >= today) {
                return true;
            }
        }
        return false;
    }

    /**
     * AC9 · at or above the colleague's open-lead limit? A blank
     * Open_Lead_Limit__c means no limit (§5 O-1). The count is the house
     * definition of an open lead: Status in {Open - Not Contacted,
     * Working - Contacted} (M4), counted in Apex because aggregate GROUPBY
     * is rejected on Lead (M7).
     */
    public static Boolean atCapacity(Id userId) {
        Integer capLimit = capacityLimitOf(userId);
        if (capLimit == null) {
            return false;
        }
        Integer held = 0;
        if (LeadOwnerDistributionConfig.openCounts.containsKey(userId)) {
            held = LeadOwnerDistributionConfig.openCounts.get(userId);
        }
        return held >= capLimit;
    }

    /** AC6/AC9 · the least-loaded eligible colleague; Rotation_Seq__c breaks ties. */
    public static Id pickLeastLoaded(List<Id> eligibleUserIds) {
        Id chosen = null;
        Integer bestCount = null;
        Integer bestSeq = null;
        for (Id uid : eligibleUserIds) {
            Integer held = LeadOwnerDistributionConfig.openCounts.containsKey(uid)
                ? LeadOwnerDistributionConfig.openCounts.get(uid) : 0;
            DiscountApprovalManager__c row =
                LeadOwnerDistributionConfig.rosterRowByUser.get(uid);
            Integer seq = (row != null && row.Rotation_Seq__c != null)
                ? row.Rotation_Seq__c.intValue() : 999999;
            if (bestCount == null
                || held < bestCount
                || (held == bestCount && seq < bestSeq)) {
                bestCount = held;
                bestSeq = seq;
                chosen = uid;
            }
        }
        return chosen;
    }

    private static Integer capacityLimitOf(Id userId) {
        DiscountApprovalManager__c row =
            LeadOwnerDistributionConfig.rosterRowByUser.get(userId);
        if (row == null || row.Open_Lead_Limit__c == null) {
            return null;
        }
        // A custom Number is always a Decimal in Apex (house pitfall).
        return row.Open_Lead_Limit__c.intValue();
    }
}
