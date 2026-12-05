/**
 * [SCRUM-506] DecisionMakerRecomputeQueueable — the async flag-recompute (P2).
 *
 * Enqueued ONCE per OCR transaction by OpportunityContactRoleDecisionMakerTrigger.
 * Async Apex runs in system context (ADR-6): the SOQL and the flag DML see and
 * write every record regardless of the enqueueing rep's sharing/FLS, so the
 * rep stays READ-ONLY on the indicator fields per the PO CRUD spec.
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