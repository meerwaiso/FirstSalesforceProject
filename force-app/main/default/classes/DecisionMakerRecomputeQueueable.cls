/**
 * [SCRUM-506] DecisionMakerRecomputeQueueable — the async flag-recompute (P2).
 *
 * Enqueued ONCE per OCR transaction by OpportunityContactRoleDecisionMakerTrigger.
 * ADR-6 intent: the flag write must not depend on the enqueueing rep's FLS —
 * the rep stays READ-ONLY on the indicator fields per the PO CRUD spec.
 * MEASURED 2026-12-05 (validate 0AfWU00000dhdFl0AI + Apex Developer Guide):
 * from API 67.0 Apex runs in USER context by default — "async = system context"
 * is NOT automatic anymore. DecisionMakerService therefore sets
 * AccessLevel.SYSTEM_MODE / WITH SYSTEM_MODE explicitly on every query and DML.
 *
 * The body is a single delegation to DecisionMakerService.recomputeForOppIds —
 * the service holds the rules, never this class (house 505 rationale).
 *
 * Operational note (design §Org-Setup): if a job ever fails (AsyncApexJob red),
 * re-run DecisionMakerBackfillBatch — that is the self-heal. There is NO
 * scheduler for 506 (no time-based rule, ADR-9).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
global without sharing class DecisionMakerRecomputeQueueable implements Queueable {

    private Set<Id> oppIds;

    global DecisionMakerRecomputeQueueable(Set<Id> oppIds) {
        this.oppIds = oppIds;
    }

    global void execute(QueueableContext qc) {
        DecisionMakerService.recomputeForOppIds(oppIds);
    }
}