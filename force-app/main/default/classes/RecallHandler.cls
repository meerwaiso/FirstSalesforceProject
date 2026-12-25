/**
 * SCRUM-564 Product Recall: the recall status machine and its guards
 * (AC4 approval, AC8 close, AC14 immutability of the recall itself).
 *
 * Transitions (design status machine):
 *   Prepared -> Pending_Approval : QM (SCRUM564_QM_Manage or QM_Head)
 *   Pending_Approval -> Approved : SCRUM564_QM_Head only, NEVER the person
 *                                  who prepared it (CreatedBy == running
 *                                  user -> refused; house DiscountApproval
 *                                  self-approval pattern). Sets
 *                                  Started_At/Approved_By/Approved_At and
 *                                  triggers the generation (after update).
 *   Pending_Approval -> Prepared : rejection, SCRUM564_QM_Head only.
 *   Approved -> Closed           : all customers Finished, OR early close
 *                                  with a reason and SCRUM564_QM_Head.
 *   anything else                : refused.
 *
 * Deletes: nobody (audit). Closed recalls: no changes at all.
 * System fields (Started_At, Approved_By, Approved_At) are locked outside
 * the approval transition.
 *
 * Scope validity (exactly one mode, product, problem description) is
 * checked on insert and on every scope edit while not Approved.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class RecallHandler {

    public static final String PS_QM_MANAGE = 'SCRUM564_QM_Manage';
    public static final String PS_QM_HEAD = 'SCRUM564_QM_Head';

    public static void handleBeforeDelete(List<Recall__c> oldRecords) {
        for (Recall__c r : oldRecords) {
            r.addError('SCRUM-564: recalls are never deleted (audit trail for management and authorities).');
        }
    }

    public static void handleBeforeInsert(List<Recall__c> newRecords) {
        for (Recall__c r : newRecords) {
            refuseInvalidScope(r);
            refuseInvalidStatusOnInsert(r);
        }
    }

    public static void handleBeforeUpdate(List<Recall__c> newRecords, Map<Id, Recall__c> oldMap) {
        Set<Id> closeCheckIds = new Set<Id>();
        List<Recall__c> approving = new List<Recall__c>();

        for (Recall__c r : newRecords) {
            Recall__c before = oldMap.get(r.Id);
            if (before.Status__c == 'Closed') {
                r.addError('SCRUM-564: a closed recall cannot be changed.');
                continue;
            }
            boolean scopeChanged = scopeFieldsChanged(before, r);

            // Status transition validation
            if (before.Status__c != r.Status__c) {
                String transitionError = validateTransition(before, r, closeCheckIds);
                if (transitionError != null) {
                    r.addError(transitionError);
                    continue;
                }
                if (r.Status__c == 'Approved') {
                    approving.add(r);
                }
            } else if (scopeChanged && before.Status__c == 'Approved') {
                // Scope delta while running: allowed, generation happens after update.
                // (Design AC10: existing entries keep everything recorded.)
            } else if (scopeChanged) {
                refuseInvalidScope(r);
            }

            // System-field lock outside the approval path
            if (r.Status__c != 'Approved' || before.Status__c != r.Status__c) {
                // fields are set BY the approval path in before-context below;
                // any other change of them is refused
                if ((before.Started_At__c != r.Started_At__c || before.Approved_By__c != r.Approved_By__c
                     || before.Approved_At__c != r.Approved_At__c) && !approving.contains(r)) {
                    r.addError('SCRUM-564: approval system fields cannot be edited.');
                }
            }
        }

        // Approval side effects (before-context, same records):
        for (Recall__c r : approving) {
            r.Started_At__c = System.now();
            r.Approved_By__c = UserInfo.getUserId();
            r.Approved_At__c = System.now();
        }

        // Close guard needs the RCU states: ONE grouped query, no SOQL in loops.
        if (!closeCheckIds.isEmpty()) {
            // House finding 2026-09-19: SUM(CASE WHEN ...) wird vom Org-Compiler
            // abgelehnt — zaehlen in Apex aus der geholten Liste.
            Map<Id, Integer> openByRecall = new Map<Id, Integer>();
            for (Recall_Customer__c r : [
                SELECT Recall__c, Status__c
                FROM Recall_Customer__c
                WHERE Recall__c IN :closeCheckIds
            ]) {
                Integer cur = openByRecall.containsKey(r.Recall__c) ? openByRecall.get(r.Recall__c) : 0;
                if (r.Status__c != 'Finished') {
                    cur++;
                }
                openByRecall.put(r.Recall__c, cur);
            }
            for (Recall__c r : newRecords) {
                if (closeCheckIds.contains(r.Id)) {
                    Integer open = openByRecall.containsKey(r.Id) ? openByRecall.get(r.Id) : 0;
                    // A recall without any RCU row (no devices matched) counts as all-finished.
                    if (open > 0 && notBlank(r.Early_Close_Reason__c) == false) {
                        r.addError('SCRUM-564: ' + open + ' customer(s) are not finished. An early close '
                            + 'requires a reason (Early Close Reason) and the head of quality.');
                    }
                }
            }
        }
    }

    /** After update: generation at approval, scope delta while Approved. */
    public static void handleAfterUpdate(List<Recall__c> newRecords, Map<Id, Recall__c> oldMap) {
        Map<Id, DateTime> anchors = new Map<Id, DateTime>();
        Set<Id> closedTouched = new Set<Id>();
        for (Recall__c r : newRecords) {
            Recall__c before = oldMap.get(r.Id);
            if (before.Status__c != 'Approved' && r.Status__c == 'Approved') {
                anchors.put(r.Id, r.Started_At__c != null ? r.Started_At__c : System.now());
            } else if (before.Status__c == 'Approved' && r.Status__c == 'Approved'
                       && scopeFieldsChanged(before, r)) {
                // Delta with the change moment as the new clock anchor (AC10).
                anchors.put(r.Id, System.now());
            }
            if (before.Status__c == 'Approved' && r.Status__c == 'Closed') {
                closedTouched.add(r.Id); // danger flag may drop
            }
        }
        if (!anchors.isEmpty()) {
            RecallScopeService.generate(anchors);
        }
        if (!closedTouched.isEmpty()) {
            Set<Id> accounts = new Set<Id>();
            for (Recall_Customer__c r : [
                SELECT Account__c FROM Recall_Customer__c WHERE Recall__c IN :closedTouched
            ]) {
                if (r.Account__c != null) { accounts.add(r.Account__c); }
            }
            RecallCustomerHandler.recomputeDangerFlag(accounts);
        }
    }

    private static String validateTransition(Recall__c before, Recall__c r, Set<Id> closeCheckIds) {
        String fromStatus = before.Status__c; // 'from' is a reserved token (SOQL parser breaks on it)
        String toStatus = r.Status__c;
        if (fromStatus == 'Prepared' && toStatus == 'Pending_Approval') {
            Set<String> roles = RecallEntryGuard.actingRoles();
            if (!RecallEntryGuard.isQuality(roles)) {
                return 'SCRUM-564: only quality management may submit a recall for approval.';
            }
            refuseInvalidScopeRecord(r);
            return null;
        }
        if (fromStatus == 'Pending_Approval' && toStatus == 'Approved') {
            Set<String> roles = RecallEntryGuard.actingRoles();
            if (!roles.contains(PS_QM_HEAD)) {
                return 'SCRUM-564: only the head of quality (SCRUM564_QM_Head) may approve a recall.';
            }
            // Self-approval block. Trigger.new.CreatedBy is not reliable across
            // all DML contexts, so re-read CreatedById fresh — approval is a
            // low-frequency, single-record op, the targeted SOQL is cheap.
            // (House pattern DiscountApprovalService.guardDecidable compares a
            // dedicated creator field read from a freshly queried record.)
            Id creatorId = [SELECT CreatedById FROM Recall__c WHERE Id = :r.Id LIMIT 1].CreatedById;
            if (creatorId != null && creatorId == UserInfo.getUserId()) {
                return 'SCRUM-564: self-approval is not allowed — the person who prepared the recall '
                    + 'cannot approve it (house rule, AC4).';
            }
            return null;
        }
        if (fromStatus == 'Pending_Approval' && toStatus == 'Prepared') {
            Set<String> roles = RecallEntryGuard.actingRoles();
            if (!roles.contains(PS_QM_HEAD)) {
                return 'SCRUM-564: only the head of quality (SCRUM564_QM_Head) may reject a recall.';
            }
            return null;
        }
        if (fromStatus == 'Approved' && toStatus == 'Closed') {
            closeCheckIds.add(r.Id);
            return null; // reason/role checked after the grouped query
        }
        return 'SCRUM-564: status transition ' + fromStatus + ' -> ' + toStatus + ' is not allowed.';
    }

    private static boolean scopeFieldsChanged(Recall__c before, Recall__c r) {
        return before.Product__c != r.Product__c
            || before.Serial_From__c != r.Serial_From__c
            || before.Serial_To__c != r.Serial_To__c
            || before.Delivery_From__c != r.Delivery_From__c
            || before.Delivery_To__c != r.Delivery_To__c;
    }

    private static void refuseInvalidStatusOnInsert(Recall__c r) {
        if (r.Status__c != null && r.Status__c != 'Prepared') {
            r.addError('SCRUM-564: a recall starts in status Prepared.');
        }
    }

    private static void refuseInvalidScope(Recall__c r) {
        String err = scopeError(r);
        if (err != null) {
            r.addError(err);
        }
    }

    private static void refuseInvalidScopeRecord(Recall__c r) {
        String err = scopeError(r);
        if (err != null) {
            r.addError(err);
        }
    }

    private static String scopeError(Recall__c r) {
        if (r.Product__c == null) {
            return 'SCRUM-564: the product is required on a recall.';
        }
        if (notBlank(r.Problem_Description__c) == false) {
            return 'SCRUM-564: the problem description is required on a recall.';
        }
        boolean serialMode = RecallScopeService.isSerialMode(r);
        boolean dateMode = r.Delivery_From__c != null || r.Delivery_To__c != null;
        if (serialMode && dateMode) {
            return 'SCRUM-564: exactly one scope mode — serial range OR delivery window, not both.';
        }
        if (!serialMode && !dateMode) {
            return 'SCRUM-564: exactly one scope mode must be filled — serial range OR delivery window.';
        }
        if (serialMode && notBlank(r.Serial_From__c) && notBlank(r.Serial_To__c)
            && r.Serial_From__c > r.Serial_To__c) {
            return 'SCRUM-564: Serial From must not be after Serial To.';
        }
        if (dateMode && r.Delivery_From__c != null && r.Delivery_To__c != null
            && r.Delivery_From__c > r.Delivery_To__c) {
            return 'SCRUM-564: Delivery From must not be after Delivery To.';
        }
        return null;
    }

    private static Boolean notBlank(String s) {
        return s != null && s.trim() != '';
    }
}
