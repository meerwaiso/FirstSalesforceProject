/**
 * [SCRUM-527] Guard auf Forecast_Line__c (Design ADR-5):
 *
 *   before insert:  OwnerId = Subject__c (Konsistenz: Sharing laeuft ueber
 *                   Owner; Systemwrites setzen beides, User-Inserts gibt es
 *                   wegen fehlendem Create-FLS ohnehin nicht).
 *   before update:  (1) Gerechnete Felder (Won/Committed/BestCase/Quarter_*
 *                       und Subject*) duerfen NIE von Hand geaendert werden —
 *                       nur der Service mit ForecastGuard.bypass.
 *                   (2) Override-Aenderung nur wenn: Running User haelt
 *                       SCRUM527_Forecast_Manager, die Zeile ist eine
 *                       Rep-Zeile und der Rep liegt im Subtree des Running
 *                       Users (AC7/AC9/AC10 — serverseitiges Backstop zur
 *                       Controller-Pruefung; ein Manager kann damit auch
 *                       nicht die eigene Zeile override\'n).
 *   before delete:  Niemand loescht Zeilen — nur ForecastGuard.bypass
 *                   (Rebuild/Rollback).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
trigger ForecastLineTrigger on Forecast_Line__c (
        before insert, before update, before delete) {

    if (Trigger.isBefore && Trigger.isInsert) {
        for (Forecast_Line__c l : Trigger.new) {
            if (l.Subject__c == null) {
                l.addError('Subject__c ist Pflicht (SCRUM-527).');
            } else {
                l.OwnerId = l.Subject__c;
            }
        }
    }

    if (Trigger.isBefore && Trigger.isUpdate) {
        // (3) Override-Aenderung → async Re-Compute der Rep-Zeile + aller
        //     Vorfahren-Rollups. Ohne diesen Enqueue bliebe der Manager-Rollup
        //     bis zum naechsten Opportunity-Event alt — Overrides muessen aber
        //     "roll up like everything else" (PO-Story). Systemwrites laufen
        //     mit bypass und erreichen diesen Pfad nie (keine Rekursion).
        Map<Id, Set<String>> recomputePairs = new Map<Id, Set<String>>();
        for (Forecast_Line__c l : Trigger.new) {
            Forecast_Line__c o = Trigger.oldMap.get(l.Id);
            if (ForecastGuard.bypass) {
                continue; // Service-/Rebuild-Pfad
            }
            // (1) Gerechnete Felder sind Schutzfelder.
            if (l.Won_Amount__c != o.Won_Amount__c
                || l.Committed_Amount__c != o.Committed_Amount__c
                || l.Best_Case_Amount__c != o.Best_Case_Amount__c
                || l.Unique_Key__c != o.Unique_Key__c
                || l.Quarter_Key__c != o.Quarter_Key__c
                || l.Subject__c != o.Subject__c
                || l.Subject_Type__c != o.Subject_Type__c) {
                l.addError('Gerechnete Felder duerfen nur automatisch '
                         + 'geaendert werden (SCRUM-527, ADR-5).');
                continue;
            }
            // (2) Override-Guard.
            Boolean overrideTouched =
                  l.Override_Committed_Amount__c != o.Override_Committed_Amount__c
               || l.Override_Reason__c != o.Override_Reason__c
               || l.Override_By__c != o.Override_By__c
               || l.Override_Date__c != o.Override_Date__c;
            if (overrideTouched) {
                Id runner = UserInfo.getUserId();
                Boolean guardOk = true;
                if (!ForecastGuard.hasPermissionSet(runner,
                                                    'SCRUM527_Forecast_Manager')) {
                    l.addError('Nur Manager mit SCRUM527_Forecast_Manager '
                             + 'duerfen Overrides setzen (AC9).');
                    guardOk = false;
                } else if (l.Subject_Type__c != 'Rep') {
                    l.addError('Overrides sind nur fuer Rep-Zeilen '
                             + 'vorgesehen (AC9).');
                    guardOk = false;
                } else if (!ForecastGuard.isUserInSubtreeOf(runner,
                                                            l.Subject__c)) {
                    l.addError('Der Rep liegt nicht in Ihrem Subtree '
                             + '(AC7).');
                    guardOk = false;
                }
                if (guardOk && !recomputePairs.containsKey(l.Subject__c)) {
                    recomputePairs.put(l.Subject__c, new Set<String>());
                }
            }
        }
        if (!recomputePairs.isEmpty()) {
            ForecastRecalcBatch.enqueue(recomputePairs);
        }
    }

    if (Trigger.isBefore && Trigger.isDelete) {
        for (Forecast_Line__c l : Trigger.old) {
            if (!ForecastGuard.bypass) {
                l.addError('Forecast-Zeilen koennen nicht geloescht werden '
                         + '(SCRUM-527, ADR-5).');
            }
        }
    }
}