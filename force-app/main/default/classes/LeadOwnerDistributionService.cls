/**
 * [SCRUM-487] The distribution rule as pure functions (§4.2, ADR-2/4) - REGION
 * DISTRIBUTION ONLY.
 *
 * CUT 2026-11-29: the absence test (AC7), the capacity test (AC9) and the
 * two-working-day takeover (AC11/AC12) are not in this PR; neither is the
 * transaction flag that told a batch-owned update from a hand move (A-3),
 * because there is no batch here any more. AC13 (a hand move is never undone)
 * still holds: nothing here re-writes an Owner on an update.
 *
 * No DML and no side effect here - the Handler (trigger side) decides what to
 * write, this class only answers "who takes this lead, and why". Every config
 * value comes from the per-transaction cache in LeadOwnerDistributionConfig,
 * so a 2000-record import costs the config reads ONCE, not once per record
 * (ADR-4, house SCRUM-424/449).
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public without sharing class LeadOwnerDistributionService {

    /**
     * §4.2 · the region a postal code belongs to: the LONGEST matching prefix
     * wins, so '2' and '21' can coexist (§2.4a). Blank / unknown -> null.
     * Two regions claiming the same prefix is a config error: the name comes
     * back with a '?!' suffix, which the Tester counts in the report - a
     * silently wrong region would be invisible.
     *
     * @param postalCode Lead.PostalCode, read only - never written back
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
     * AC6 · the least-loaded eligible colleague; Rotation_Seq__c breaks ties,
     * so inside a region the leads are dealt out in turn. The count is the
     * per-transaction tally in Config, which already carries this chunk's own
     * leads, so 9 leads in one run spread 3/3/3 over three colleagues.
     */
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
}
