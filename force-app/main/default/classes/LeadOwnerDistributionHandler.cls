/**
 * [SCRUM-487] The single trigger entry point: owner assignment on insert,
 * hand-move marking on update (ADR-1).
 *
 * AC3 HARD RULE: an import of several thousand leads must never fail because
 * of the distribution. Every exception is caught here at the lowest possible
 * level; a trigger that rethrows fails the imported records themselves
 * (measured failure mode of SCRUM-449).
 *
 * A-3: the flag in LeadOwnerDistributionService marks a batch-owned update, so
 * the batch's own write never looks like a hand move (AC11 vs AC13).
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public without sharing class LeadOwnerDistributionHandler {

    // ---- insert: assign the owner (AC1-AC10) ------------------------------
    public static void assignOnInsert(List<SObject> newLeads) {
        List<Lead> fresh = new List<Lead>();
        for (SObject so : newLeads) {
            Lead l = (Lead) so;
            if (l == null) {
                continue;
            }
            // MEASURED (probe): inside beforeInsert the record has NO Id yet
            // (a null Id passed the old guard and silently skipped all 3 probe
            // leads: TRIGGER fired new=3, REASON=null). Never test l.Id here.
            // An inserted Lead also already carries OwnerId = the creating
            // user, so "already owned" cannot be decided from OwnerId alone:
            // an owner EQUAL to CreatedById is the platform default and the
            // lead still has to be distributed (PO: every new lead is given to
            // a salesperson when it comes in, also when a colleague types it
            // in). An owner that differs from CreatedById was put there
            // deliberately by that colleague — a hand move, kept and marked.
            Boolean handPicked = (l.OwnerId != null && l.CreatedById != null
                && l.OwnerId != l.CreatedById);
            if (handPicked) {
                l.Owner_Distribution__c =
                    LeadOwnerDistributionConfig.REASON_HAND;
                l.Owner_Change_On__c = Datetime.now();
                continue;
            }
            fresh.add(l);
        }
        // DIAGNOSTIC (probe): shows how far the insert half gets
        System.debug('SCRUM-487 HANDLER fresh=' + fresh.size()
            + ' of ' + newLeads.size());
        if (fresh.isEmpty()) {
            return;
        }
        try {
            LeadOwnerDistributionConfig.loadOnce();
            LeadOwnerDistributionConfig.seedCounts();

            System.debug('SCRUM-487 HANDLER loaded='
                + LeadOwnerDistributionConfig.loaded
                + ' loadFailed=' + LeadOwnerDistributionConfig.loadFailed
                + ' roster=' + LeadOwnerDistributionConfig.rosterRowByUser.size()
                + ' regions=' + LeadOwnerDistributionConfig.regionByIdByName.size()
                + ' fallback=' + LeadOwnerDistributionConfig.fallbackUserId
                + ' counts=' + LeadOwnerDistributionConfig.openCounts.size());
            if (LeadOwnerDistributionConfig.loadFailed) {
                markConfigFailure(fresh);
                return;
            }

            // Batch-internal tally: inside one insert the leads of THIS chunk
            // already balance each other, so 2000 leads in one import spread
            // over the colleagues instead of picking the same person 2000x.
            Map<Id, Integer> chunkCount = new Map<Id, Integer>();

            Date today = Date.today();

            for (Lead l : fresh) {
                String region =
                    LeadOwnerDistributionService.resolveRegion(l.PostalCode);

                boolean skippedAbsent = false;
                boolean skippedVoll = false;
                List<Id> eligible = new List<Id>();

                for (DiscountApprovalManager__c row :
                        LeadOwnerDistributionService.membersOfRegion(region)) {
                    if (row == null || row.Rep__c == null) {
                        continue;
                    }
                    Id candidate = row.Rep__c;
                    if (LeadOwnerDistributionService.absentOn(candidate, today)) {
                        skippedAbsent = true;
                        continue;
                    }
                    if (LeadOwnerDistributionService.atCapacity(candidate)) {
                        skippedVoll = true;
                        continue;
                    }
                    eligible.add(candidate);
                }

                Id chosen = null;
                String reason = null;

                if (region == null) {
                    chosen = LeadOwnerDistributionConfig.fallbackUserId;
                    reason = (chosen != null)
                        ? LeadOwnerDistributionConfig.REASON_OHNE_POSTALCODE
                        : LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG;
                } else if (!eligible.isEmpty()) {
                    chosen = LeadOwnerDistributionService.pickLeastLoaded(eligible);
                    if (skippedAbsent) {
                        reason = LeadOwnerDistributionConfig.REASON_SKIPPED_ABSENT;
                    } else if (skippedVoll) {
                        reason = LeadOwnerDistributionConfig.REASON_SKIPPED_VOLL;
                    } else {
                        reason = LeadOwnerDistributionConfig.REASON_REGION;
                    }
                } else {
                    chosen = LeadOwnerDistributionConfig.fallbackUserId;
                    if (chosen == null) {
                        reason = LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG;
                    } else if (skippedVoll) {
                        // AC9: the region ran out because someone holds too many
                        // open leads — the reason says that, not 'ohne eligible',
                        // which would hide the cause from sales management.
                        reason = LeadOwnerDistributionConfig.REASON_SKIPPED_VOLL;
                    } else if (skippedAbsent) {
                        reason = LeadOwnerDistributionConfig.REASON_SKIPPED_ABSENT;
                    } else {
                        // A region the roster table simply has nobody in.
                        reason = LeadOwnerDistributionConfig.REASON_REGION_OHNE_ELIGIBLE;
                    }
                }

                if (chosen == null) {
                    // Nothing to assign: no Owner_Prev__, no trace write at all.
                    if (reason != LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG) {
                        continue;
                    }
                    l.Owner_Distribution__c = reason;
                    continue;
                }

                l.OwnerId = chosen;
                l.Owner_Distribution__c = reason;
                l.Owner_Region__c = region;
                l.Owner_Change_On__c = Datetime.now();
                l.Owner_Distributed__c = true;
                l.Owner_Prev__c = null; // AC1: never already owned on insert

                // Batch-internal tally: this chunk's own leads already count.
                Integer seen = chunkCount.containsKey(chosen)
                    ? chunkCount.get(chosen) : 0;
                chunkCount.put(chosen, seen + 1);
                LeadOwnerDistributionConfig.openCounts.put(chosen,
                    (LeadOwnerDistributionConfig.openCounts.containsKey(chosen)
                        ? LeadOwnerDistributionConfig.openCounts.get(chosen) : 0)
                        + 1);
            }
        } catch (Exception e) {
            // AC3: an import must never fail because of the distribution.
            // 'Error' is not a picklist value, so this lead keeps the state
            // 'untouched' and stays visible as unassigned in the report.
            System.debug('SCRUM-487 assignOnInsert failed: '
                + e.getMessage() + '; leads left unassigned');
        }
    }

    // ---- update: a hand move is marked (AC13) -----------------------------
    public static void markHandMove(List<SObject> newLeads,
                                    Map<Id, SObject> oldMap) {
        if (LeadOwnerDistributionService.automaticMoveInProgress) {
            return; // A-3: the batch owns this update (AC11)
        }
        try {
            for (SObject so : newLeads) {
                Lead nu = (Lead) so;
                if (nu == null || nu.Id == null) {
                    continue;
                }
                Lead old = oldMap == null ? null : (Lead) oldMap.get(nu.Id);
                if (old == null) {
                    continue;
                }
                Id before = old.OwnerId;
                Id after = nu.OwnerId;
                if (before == after) {
                    continue;
                }
                if (after == null) {
                    // AC14: the PO decision — de-owning is not a hand move.
                    continue;
                }
                nu.Owner_Prev__c = before;
                nu.Owner_Change_On__c = Datetime.now();
                nu.Owner_Distribution__c =
                    LeadOwnerDistributionConfig.REASON_HAND;
                nu.Owner_Distributed__c = false;
            }
        } catch (Exception e) {
            System.debug('SCRUM-487 markHandMove failed: ' + e.getMessage());
        }
    }

    private static void markConfigFailure(List<Lead> fresh) {
        for (Lead l : fresh) {
            l.Owner_Distribution__c =
                LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG;
        }
    }
}
