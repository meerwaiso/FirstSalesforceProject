/**
 * [SCRUM-507] CommissionSplitHandler — the AC6 rule, in two halves.
 *
 * validateSplits (BEFORE insert/update): all splits of one deal must add up to
 * EXACTLY 100 percent. The message names the deal and the sum, because AC6 asks
 * for the wording, not just a rejection: "Split <deal> ergibt <sum> % statt
 * 100 %". Deleting a split is deliberately NOT blocked (design: "Löschen eines
 * Splits ist erlaubt") — that path produces a flagged deal instead, which is what
 * keeps a won deal from disappearing silently.
 *
 * refreshDealFlags (AFTER): a WON deal whose splits do not add up to 100 — or of
 * which there are none — is marked on the deal with Commission_Issue_Reason__c
 * and thereby shows up in the ListView "Nicht abrechenbare Deals". The reason is
 * cleared again as soon as the split is valid or the deal is no longer won.
 *
 * Bulkification (design Governor section): every source is read once for the whole
 * batch before the loop; no SOQL and no DML inside a loop.
 *
 * Recursion: refreshDealFlags writes the Opportunity, which fires
 * OpportunityCommissionTrigger. The flag field is not a stage or amount change, so
 * no event is produced from it — and the static guard below makes re-entry into
 * this handler impossible regardless.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class CommissionSplitHandler {

    private static final Decimal REQUIRED_SUM = 100.00;
    private static final String REASON_MISSING = 'Split fehlt';
    private static final String REASON_PREFIX = 'Split ergibt ';

    /** Static re-entry guard (house pattern). */
    private static Boolean running = false;

    /**
     * Rejects the save when the splits of a deal do not add up to exactly 100 %.
     *
     * @param newRows  the rows being inserted or updated
     * @param oldMap   null on insert; on update the previous versions, used to
     *                 take a row that moved to another deal out of the old sum
     */
    public static void validateSplits(
        List<Deal_Commission_Split__c> newRows,
        Map<Id, Deal_Commission_Split__c> oldMap
    ) {
        if (newRows == null || newRows.isEmpty()) {
            return;
        }

        Set<Id> dealIds = new Set<Id>();
        Set<Id> rowIdsInTransaction = new Set<Id>();
        for (Deal_Commission_Split__c s : newRows) {
            if (s.Opportunity__c != null) {
                dealIds.add(s.Opportunity__c);
            }
            if (s.Id != null) {
                rowIdsInTransaction.add(s.Id);
            }
        }
        if (oldMap != null) {
            for (Deal_Commission_Split__c o : oldMap.values()) {
                if (o.Opportunity__c != null) {
                    dealIds.add(o.Opportunity__c);
                }
                rowIdsInTransaction.add(o.Id);
            }
        }
        if (dealIds.isEmpty()) {
            return;
        }

        // 1. share of every row that is NOT in this transaction
        Map<Id, Decimal> persistedSums = new Map<Id, Decimal>();
        for (AggregateResult ar : [
            SELECT Opportunity__c dealId, SUM(Share_Percent__c) total
            FROM Deal_Commission_Split__c
            WHERE Opportunity__c IN :dealIds
              AND Id NOT IN :rowIdsInTransaction
            GROUP BY Opportunity__c
        ]) {
            Decimal t = (Decimal) ar.get('total');
            persistedSums.put((Id) ar.get('dealId'), t == null ? 0 : t);
        }

        // 2. add the rows of this transaction on top
        Map<Id, Decimal> pendingSums = new Map<Id, Decimal>();
        for (Deal_Commission_Split__c s : newRows) {
            if (s.Opportunity__c == null) {
                continue;
            }
            Decimal pct = s.Share_Percent__c == null ? 0 : s.Share_Percent__c;
            pendingSums.put(
                s.Opportunity__c,
                (pendingSums.containsKey(s.Opportunity__c) ? pendingSums.get(s.Opportunity__c) : 0) + pct
            );
        }

        // 3. deal identifiers for the error message (AC6 wants the deal named)
        Map<Id, Opportunity> deals = new Map<Id, Opportunity>([
            SELECT Id, Name, OrderNumber__c
            FROM Opportunity
            WHERE Id IN :dealIds
        ]);

        List<Deal_Commission_Split__c> rejected = new List<Deal_Commission_Split__c>();
        for (Id dealId : dealIds) {
            Decimal sum =
                (persistedSums.containsKey(dealId) ? persistedSums.get(dealId) : 0) +
                (pendingSums.containsKey(dealId) ? pendingSums.get(dealId) : 0);

            if (sum.setScale(2) == REQUIRED_SUM.setScale(2)) {
                continue;
            }

            Opportunity d = deals.get(dealId);
            String dealLabel = d == null
                ? String.valueOf(dealId)
                : (String.isBlank(d.OrderNumber__c) ? d.Name : d.OrderNumber__c);

            String message =
                'Split ' + dealLabel + ' ergibt ' + trim(sum) + ' % statt 100 % — Aufteilung nicht speicherbar.';

            // the whole deal is rejected, not just the offending row: a half-saved
            // split would leave the deal in exactly the state AC6 forbids
            for (Deal_Commission_Split__c s : newRows) {
                if (s.Opportunity__c == dealId) {
                    s.addError(message);
                    rejected.add(s);
                }
            }
        }
    }

    /**
     * Sets or clears Commission_Issue_Reason__c on the affected deals.
     * Reason strings all start with "Split" — that is what the ListView filter
     * relies on (see objects/Opportunity/listViews/Nicht_Abrechenbare_Deals).
     */
    public static void refreshDealFlags(Set<Id> dealIds) {
        if (dealIds == null || dealIds.isEmpty() || running) {
            return;
        }
        running = true;
        try {
            Map<Id, Opportunity> deals = new Map<Id, Opportunity>([
                SELECT Id, IsWon, StageName, Commission_Issue_Reason__c
                FROM Opportunity
                WHERE Id IN :dealIds
            ]);
            if (deals.isEmpty()) {
                return;
            }

            // splits per deal, one query for the whole batch
            Map<Id, Decimal> splitSums = new Map<Id, Decimal>();
            Map<Id, Integer> splitCounts = new Map<Id, Integer>();
            for (AggregateResult ar : [
                SELECT Opportunity__c dealId, SUM(Share_Percent__c) total, COUNT(Id) cnt
                FROM Deal_Commission_Split__c
                WHERE Opportunity__c IN :dealIds
                GROUP BY Opportunity__c
            ]) {
                Id dealId = (Id) ar.get('dealId');
                Decimal t = (Decimal) ar.get('total');
                splitSums.put(dealId, t == null ? 0 : t);
                splitCounts.put(dealId, (Integer) ar.get('cnt'));
            }

            List<Opportunity> toUpdate = new List<Opportunity>();
            for (Opportunity d : deals.values()) {
                String desired = reasonFor(d, splitSums, splitCounts);
                String current = d.Commission_Issue_Reason__c;

                Boolean needsWrite = (desired == null && current != null)
                    || (desired != null && desired != current);

                if (needsWrite) {
                    toUpdate.add(new Opportunity(
                        Id = d.Id,
                        Commission_Issue_Reason__c = desired
                    ));
                }
            }

            if (!toUpdate.isEmpty()) {
                update toUpdate;
            }
        } finally {
            running = false;
        }
    }

    /** The reason a deal should carry, or null when it is commissionable. */
    private static String reasonFor(
        Opportunity d,
        Map<Id, Decimal> splitSums,
        Map<Id, Integer> splitCounts
    ) {
        // only WON deals are commissionable at all; anything else stays clean
        Boolean isWon = d.IsWon == true || d.StageName == 'Closed Won';
        if (!isWon) {
            return null;
        }

        Integer count = splitCounts.containsKey(d.Id) ? splitCounts.get(d.Id) : 0;
        if (count == 0) {
            return REASON_MISSING;
        }

        Decimal sum = splitSums.containsKey(d.Id) ? splitSums.get(d.Id) : 0;
        if (sum.setScale(2) != REQUIRED_SUM.setScale(2)) {
            return REASON_PREFIX + trim(sum) + ' %';
        }

        return null;
    }

    /** 80.00 instead of 80.0000 — the message must read like the AC wording. */
    private static String trim(Decimal value) {
        return value.setScale(2, RoundingMode.HALF_UP).toPlainString();
    }
}