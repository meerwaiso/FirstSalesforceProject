/**
 * [SCRUM-487] The single trigger entry point: owner assignment on insert,
 * hand-move marking on update (ADR-1) - REGION DISTRIBUTION ONLY.
 *
 * SCRUM-536 (2026-12-16) adds here: country-first region resolution (reason
 * 'Country', the postal rule stays as fallback), the absence skip via
 * Service.eligibleReps (AC3), and the fallback QUEUE replacing the fallback
 * PERSON (ADR-3). The capacity limit (AC9) and the two-working-day takeover
 * (AC11/AC12) stay out of this story. markHandMove additionally leaves the
 * Reassigned_Deactivation writes of LeadRedistributionBatch alone while that
 * batch owns the transaction (ADR-4, finding B4). What still decides here:
 * the region, the colleagues that region has TODAY, the queue, and the
 * fairness tally inside a run.
 *
 * AC3 HARD RULE: an import of several thousand leads must never fail because
 * of the distribution. Every exception is caught here at the lowest possible
 * level; a trigger that rethrows fails the imported records themselves
 * (measured failure mode of SCRUM-449).
 *
 * @author developer-agent
 * @date 2026-11-29 (SCRUM-536 extension 2026-12-16)
 */
public without sharing class LeadOwnerDistributionHandler {

    // ---- insert: assign the owner (AC1-AC6, AC10) -------------------------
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
            // deliberately by that colleague - a hand move, kept and marked.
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
        if (fresh.isEmpty()) {
            return;
        }
        try {
            LeadOwnerDistributionConfig.loadOnce();
            LeadOwnerDistributionConfig.seedCounts();

            if (LeadOwnerDistributionConfig.loadFailed) {
                markConfigFailure(fresh);
                return;
            }

            // Batch-internal tally: inside one insert the leads of THIS chunk
            // already balance each other, so 2000 leads in one import spread
            // over the colleagues instead of picking the same person 2000x.
            Map<Id, Integer> chunkCount = new Map<Id, Integer>();

            for (Lead l : fresh) {
                // SCRUM-536 ADR-2: country FIRST, postal stays as fallback.
                // The reason records WHICH rule resolved, so the fairness
                // report can tell a Country from a Region assignment.
                String region =
                    LeadOwnerDistributionService.resolveRegionByCountry(l.Country);
                String reason = (region != null)
                    ? LeadOwnerDistributionConfig.REASON_COUNTRY
                    : null;
                if (region == null) {
                    region = LeadOwnerDistributionService.resolveRegion(l.PostalCode);
                    if (region != null) {
                        reason = LeadOwnerDistributionConfig.REASON_REGION;
                    }
                }

                // SCRUM-536 AC3: an absent colleague is simply not eligible.
                List<Id> eligible =
                    LeadOwnerDistributionService.eligibleReps(region);

                Id chosen = null;

                if (region == null) {
                    chosen = LeadOwnerDistributionConfig.fallbackQueueId;
                    reason = (chosen != null)
                        ? LeadOwnerDistributionConfig.REASON_OHNE_POSTALCODE
                        : LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG;
                } else if (!eligible.isEmpty()) {
                    chosen = LeadOwnerDistributionService.pickLeastLoaded(eligible);
                } else {
                    // AC4/AC10: a region with nobody available TODAY - nobody
                    // on the roster, or all of them absent - goes to the queue.
                    chosen = LeadOwnerDistributionConfig.fallbackQueueId;
                    reason = (chosen == null)
                        ? LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG
                        : LeadOwnerDistributionConfig.REASON_REGION_OHNE_ELIGIBLE;
                }

                if (chosen == null) {
                    // Nothing to assign: no Owner_Prev__, no trace write at all
                    // except the countable config state.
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
                // SCRUM-536 B4/ADR-4: a redistribution write is NOT a hand
                // move. While the batch owns the transaction and the record
                // itself carries the Reassigned_Deactivation reason, the
                // mechanism values the batch wrote stay untouched. Every
                // other owner change is still marked Hand exactly as in 487
                // (AC5/AC13 unchanged).
                if (LeadOwnerDistributionConfig.redistributionRun
                    && nu.Owner_Distribution__c
                        == LeadOwnerDistributionConfig.REASON_REASSIGNED) {
                    continue;
                }
                Id before = old.OwnerId;
                Id after = nu.OwnerId;
                if (before == after) {
                    continue;
                }
                if (after == null) {
                    // AC14: the PO decision - de-owning is not a hand move.
                    continue;
                }
                // ADR-3 (SCRUM-536): Owner_Prev__c is a Lookup(User), but the
                // 536 handler can assign the fallback QUEUE (a Group) as
                // OwnerId - so `before` may be a Group Id. Writing a Group Id
                // into the User lookup is a save-time rejection that the
                // try/catch below cannot catch (it is not an Apex exception).
                // Guard: record the previous owner only when it is a User.
                // Every other stamp runs unconditionally - AC13 hand-move
                // protection applies to queue->user just like user->user.
                if (before == null
                    || before.getSObjectType() == Schema.User.SObjectType) {
                    nu.Owner_Prev__c = before;
                }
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