/**
 * [SCRUM-527] Opportunity-Trigger: sammelt die betroffenen (Owner, Quartal)-
 * Paare und enqueued den async Re-Compute (ForecastRecalcBatch).
 *
 * Kein DML im Trigger (house: CaseOpenCountTrigger) — der Batch laeuft im
 * System-Kontext (ADR-3), Rekursion ist ausgeschlossen (der Batch schreibt
 * nur Forecast-Objekte, nie Opportunities).
 *
 * Betroffene Events (Design):
 *   - after insert/undelete: Owner + CloseDate der neuen Zeile
 *   - after delete:          Owner + CloseDate der geloeschten Zeile
 *   - after update:          nur wenn OwnerId, CloseDate, StageName,
 *                            Is_Committed__c oder Amount geaendert wurden —
 *                            dann ALT UND NEU (Owner-Wechsel AC6: beide Reps;
 *                            CloseDate-Verschiebung AC5: der Service rechnet
 *                            ohnehin alle 8 Scope-Quartale des Users neu).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
trigger OpportunityForecastTrigger on Opportunity (
        after insert, after update, after delete, after undelete) {

    // FLS-Gate (SCRUM-527, gemessener tmpVar1-Vorfall): Der Recompute-Pfad
    // liest Is_Committed__c und schreibt Forecast-Felder. Laeuft der Trigger
    // im Kontext eines Users ohne FLS auf Is_Committed__c (z. B. in-Test-
    // angelegte User fremder Haus-Tests, die mein PS nie bekommen), dann
    // fault die Query/DML-Schicht (tmpVar1 bzw. "fields being inaccessible")
    // mitten in der fremden Transaction. In dem Fall wird nicht enqueued;
    // Sales-User sollten alle das _Read-PS tragen (house fls-gate-Regel),
    // fuer Uebrigkeitsfaelle konvergiert der Rebuilder-WebLink (Sales Ops).
    // User mit SCRUM527_Forecast_Read PS triggern regulaer.
    if (!Opportunity.Is_Committed__c.getDescribe().isAccessible()) {
        return;
    }

    Map<Id, Set<String>> pairs = new Map<Id, Set<String>>();

    if (Trigger.isInsert || Trigger.isUndelete) {
        for (Opportunity o : Trigger.new) {
            ForecastGuard.addAffectedPair(pairs, o.OwnerId, o.CloseDate);
        }
    } else if (Trigger.isDelete) {
        for (Opportunity o : Trigger.old) {
            ForecastGuard.addAffectedPair(pairs, o.OwnerId, o.CloseDate);
        }
    } else if (Trigger.isUpdate) {
        for (Integer i = 0; i < Trigger.new.size(); i++) {
            Opportunity n = Trigger.new[i];
            Opportunity o = Trigger.old[i];
            Boolean relevant = n.OwnerId != o.OwnerId
                || n.CloseDate != o.CloseDate
                || n.StageName != o.StageName
                || n.Is_Committed__c != o.Is_Committed__c
                || n.Amount != o.Amount;
            if (!relevant) {
                continue;
            }
            // Alt UND Neu (AC5/AC6): der Service rechnet alle 8 Scope-Quartale
            // je affected User — Owner-Wechsel und Quartals-Verschiebung fallen
            // damit automatisch richtig aus (Notizen #3).
            ForecastGuard.addAffectedPair(pairs, o.OwnerId, o.CloseDate);
            ForecastGuard.addAffectedPair(pairs, n.OwnerId, n.CloseDate);
        }
    }

    if (!pairs.isEmpty()) {
        ForecastRecalcBatch.enqueue(pairs);
    }
}