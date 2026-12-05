/**
 * [SCRUM-507] CommissionStatementLineRollupHandler — haelt
 * Commission_Statement__c.Total_Commission__c auf die exakte Summe der gerundeten
 * Positionsbetaege.
 *
 * Warum Trigger und keine Formel: die Summe muss auf den Cent gleich der Summe der
 * GERUNDTEN Zeilen sein (T6/AC12), und die Zeilen werden bei jeder Neuberechnung
 * per delete+insert ersetzt. Ein Rollup auf den AFTER-Ereignissen sieht den
 * Zustand der ganzen Batch, damit "Total == Summe der Zeilen" auch nach einer
 * Teilkorrektur gilt.
 *
 * Nur eine Aggregat-SOQL und ein DML-Statement pro Aufruf (Governor, Design).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
public without sharing class CommissionStatementLineRollupHandler {

    /**
     * Rechnet die Gesamtprovision fuer alle uebergebenen Abrechnungen neu.
     * Eine Abrechnung ohne Zeilen steht auf 0,00.
     */
    public static void rollup(Set<Id> statementIds) {
        if (statementIds == null || statementIds.isEmpty()) {
            return;
        }

        Map<Id, Decimal> sums = new Map<Id, Decimal>();
        for (AggregateResult ar : [
            SELECT Statement__c stmtId, SUM(Commission_Amount__c) total
            FROM Commission_Statement_Line__c
            WHERE Statement__c IN :statementIds
            GROUP BY Statement__c
        ]) {
            Id stmtId = (Id) ar.get('stmtId');
            Decimal total = (Decimal) ar.get('total');
            sums.put(stmtId, total == null ? 0 : total);
        }

        List<Commission_Statement__c> toUpdate = new List<Commission_Statement__c>();
        for (Commission_Statement__c s : [
            SELECT Id, Total_Commission__c
            FROM Commission_Statement__c
            WHERE Id IN :statementIds
        ]) {
            Decimal target = sums.containsKey(s.Id) ? sums.get(s.Id) : 0;
            Decimal current = s.Total_Commission__c == null ? 0 : s.Total_Commission__c;
            // only write when the value really changes -> repeated runs stay quiet
            if (current.setScale(2) != target.setScale(2)) {
                toUpdate.add(new Commission_Statement__c(
                    Id = s.Id,
                    Total_Commission__c = target
                ));
            }
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }
}