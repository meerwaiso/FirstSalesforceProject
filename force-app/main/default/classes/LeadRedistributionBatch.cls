/**
 * [SCRUM-536 AC6] Redistributes the OPEN leads owned by deactivated reps.
 *
 * House SCRUM-388: Batchable + QueryLocator, chunk 200, no SOQL in loops.
 * Candidates = OPEN leads (Config.OPEN_STATUSES, the same definition as the
 * insert path) owned by an inactive User - the semi-join covers deactivation
 * AND deletion (a deleted User remains as IsActive=false). Closed and
 * converted leads are never read (the query filters).
 *
 * Per lead: region = the existing Owner_Region__c, else re-resolve
 * (Country -> postal, ADR-2). Eligible = the region's roster minus the
 * departed rep minus the absent colleagues (AC3). pickLeastLoaded (AC2
 * fairness: the openCounts seed per chunk transaction plus the chunk-internal
 * tally). Nobody eligible -> the fallback queue (AC4). Queue missing or
 * unreadable as well -> Owner_Distribution__c = 'Config_Zugang' trace only,
 * no owner write (the insert path's tier, mirrored - dev decision D8): the
 * lead stays countable and is never silently dropped.
 *
 * Writes: OwnerId, Owner_Prev__c (the old owner), Owner_Change_On__c,
 * Owner_Distributed__c = true, Owner_Distribution__c =
 * 'Reassigned_Deactivation'. Config.redistributionRun is set around the
 * update so the lead trigger's markHandMove does not stamp these writes as
 * Hand (ADR-4/B4), and reset in a finally.
 *
 * The job NEVER writes a User field (483 ADR-4).
 *
 * @author developer-agent
 * @date 2026-12-16
 */
global class LeadRedistributionBatch implements Database.Batchable<SObject> {

    global Database.QueryLocator start(Database.BatchableContext bc) {
        // The status list is inlined from Config's single source of truth -
        // string SOQL cannot bind a List, and the values are platform
        // constants, never user input.
        String statuses = '\''
            + String.join(LeadOwnerDistributionConfig.OPEN_STATUSES, '\', \'')
            + '\'';
        return Database.getQueryLocator(
            'SELECT Id, OwnerId, Owner_Region__c, PostalCode, Country, '
            + 'Owner_Distribution__c '
            + 'FROM Lead '
            + 'WHERE Status IN (' + statuses + ') '
            + 'AND IsConverted = false '
            + 'AND OwnerId IN (SELECT Id FROM User WHERE IsActive = false)'
        );
    }

    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        LeadOwnerDistributionConfig.loadOnce();
        if (LeadOwnerDistributionConfig.loadFailed) {
            // The config is unreadable in this transaction: nothing decides.
            // Mirrors the insert path tier - a countable trace, no owner
            // write, never a silent green that behaves dead.
            List<Lead> traceOnly = new List<Lead>();
            for (SObject so : scope) {
                Lead l = (Lead) so;
                l.Owner_Distribution__c =
                    LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG;
                traceOnly.add(l);
            }
            update traceOnly;
            System.debug('SCRUM-536 REDIST config load failed; '
                + traceOnly.size() + ' leads marked Config_Zugang');
            return;
        }
        LeadOwnerDistributionConfig.seedCounts();

        List<Lead> changed = new List<Lead>();
        Map<Id, Integer> chunkCount = new Map<Id, Integer>();

        for (SObject so : scope) {
            Lead l = (Lead) so;
            if (l == null) {
                continue;
            }
            Id deactivated = l.OwnerId;

            String region = l.Owner_Region__c;
            if (region == null) {
                region = LeadOwnerDistributionService.resolveRegionForLead(l);
            }

            // Eligible: the region's roster minus the departed rep minus the
            // absent colleagues (AC3).
            List<Id> eligible = new List<Id>();
            for (Id uid : LeadOwnerDistributionService.eligibleReps(region)) {
                if (uid != deactivated) {
                    eligible.add(uid);
                }
            }

            Id target = eligible.isEmpty()
                ? null
                : LeadOwnerDistributionService.pickLeastLoaded(eligible);
            if (target == null) {
                target = LeadOwnerDistributionConfig.fallbackQueueId;
            }

            if (target == null) {
                // Nobody and no queue: a countable trace only, the lead stays
                // with its (inactive) owner - never silently dropped (D8).
                l.Owner_Distribution__c =
                    LeadOwnerDistributionConfig.REASON_CONFIG_ZUGANG;
                changed.add(l);
                continue;
            }

            l.OwnerId = target;
            l.Owner_Prev__c = deactivated;
            l.Owner_Change_On__c = Datetime.now();
            l.Owner_Distributed__c = true;
            l.Owner_Distribution__c =
                LeadOwnerDistributionConfig.REASON_REASSIGNED;
            changed.add(l);

            // Chunk-internal tally: this chunk's own leads already count, so
            // 200 orphaned leads are dealt out in turn instead of landing on
            // one person (AC2).
            Integer seen = chunkCount.containsKey(target)
                ? chunkCount.get(target) : 0;
            chunkCount.put(target, seen + 1);
            LeadOwnerDistributionConfig.openCounts.put(target,
                (LeadOwnerDistributionConfig.openCounts.containsKey(target)
                    ? LeadOwnerDistributionConfig.openCounts.get(target) : 0)
                        + 1);
        }

        if (changed.isEmpty()) {
            return;
        }
        // ADR-4/B4: mark the transaction as batch-owned so markHandMove
        // leaves the Reassigned_Deactivation writes alone.
        LeadOwnerDistributionConfig.redistributionRun = true;
        try {
            update changed;
        } finally {
            LeadOwnerDistributionConfig.redistributionRun = false;
        }
        System.debug('SCRUM-536 REDIST chunk redistributed: '
            + changed.size() + ' leads');
    }

    global void finish(Database.BatchableContext bc) {
        // House 388: nothing to roll up here - the per-chunk state lives in
        // the per-transaction Config cache and dies with the chunk.
    }
}