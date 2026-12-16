/**
 * [SCRUM-487] The distribution rule as pure functions (§4.2, ADR-2/4) - REGION
 * DISTRIBUTION ONLY.
 *
 * CUT 2026-11-29: the capacity test (AC9) and the two-working-day takeover
 * (AC11/AC12) are not in this cut. SCRUM-536 (2026-12-16) adds the absence
 * test (AC3, eligibleReps), the country -> region resolution (ADR-2:
 * country-first, the postal code stays as fallback) and the combined lead
 * resolver. AC13 (a hand move is never undone) still holds: nothing here
 * re-writes an Owner on an update.
 *
 * No DML and no side effect here - the Handler (trigger side) and
 * LeadRedistributionBatch (SCRUM-536) decide what to write, this class only
 * answers "who takes this lead, and why". Every config value comes from the
 * per-transaction cache in LeadOwnerDistributionConfig, so a 2000-record
 * import costs the config reads ONCE, not once per record (ADR-4, house
 * SCRUM-424/449).
 *
 * @author developer-agent
 * @date 2026-11-29 (SCRUM-536 extension 2026-12-16)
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

    /**
     * [SCRUM-536 ADR-2] · the region a lead's country belongs to: exact match
     * on the country name as stored in Lead.Country (trim + upper case;
     * R-1: measured data shape is NAMES - USA, France, Japan - not ISO-2).
     * Blank / unknown -> null. Two
     * regions claiming the same country is a config error: the name comes
     * back with a '?!' suffix (house pattern, same as the postal collision) -
     * countable in the report, never silently wrong.
     *
     * @param countryCode the lead's country value (Lead.Country - measured via
     *        describe: Lead has NO "CountryCode" field, the design doc's name
     *        does not exist on the platform), read only - never written back
     * @return region name (with '?!' on a collision) or null
     */
    public static String resolveRegionByCountry(String countryCode) {
        String cc = (countryCode == null) ? null : countryCode.trim().toUpperCase();
        if (cc == null || cc == '') {
            return null;
        }
        List<String> names = LeadOwnerDistributionConfig.namesByCountry.get(cc);
        if (names == null || names.isEmpty()) {
            return null;
        }
        if (names.size() > 1) {
            return names[0] + '?!';
        }
        return names[0];
    }

    /**
     * [SCRUM-536 ADR-2] · the combined resolver: country match FIRST, then
     * the 487 postal prefix. A lead without a country keeps flowing through
     * the postal rule - no lead is left region-less (business rule).
     */
    public static String resolveRegionForLead(Lead l) {
        if (l == null) {
            return null;
        }
        String byCountry = resolveRegionByCountry(l.Country);
        if (byCountry != null) {
            return byCountry;
        }
        return resolveRegion(l.PostalCode);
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
     * [SCRUM-536 AC3] · the reps that can actually take a lead TODAY: the
     * members of the region minus the users with an active absence window
     * (O-5: an open window means absent until edited). Empty list, never null.
     */
    public static List<Id> eligibleReps(String regionName) {
        List<Id> eligible = new List<Id>();
        Set<Id> absent = LeadOwnerDistributionConfig.absentUserIds;
        for (DiscountApprovalManager__c row : membersOfRegion(regionName)) {
            if (row == null || row.Rep__c == null) {
                continue;
            }
            if (absent != null && absent.contains(row.Rep__c)) {
                continue;
            }
            eligible.add(row.Rep__c);
        }
        return eligible;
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